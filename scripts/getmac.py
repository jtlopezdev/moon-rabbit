# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Budget GetMac trials and request a single, explicitly selected Quality retry."""

import argparse
from datetime import datetime, timedelta, timezone
from http.client import HTTPException, HTTPSConnection
import json
import os
import re
import subprocess
import sys


REPO = "jtlopezdev/moon-rabbit"
NO_RUNNER = "The job was not acquired by Runner of type hosted even after multiple attempts"
TRIAL_MINUTES = {"accessibility": 60, "release": 40, "all": 100}
RECOVERY_LIMIT = 1500
TRIAL_LIMIT = 150


def usage():
    # Keep the usage-only credential off the command line and never follow redirects.
    token = os.environ.get("GETMAC_USAGE_TOKEN")
    if not token or not re.fullmatch(r"[!-~]+", token):
        raise ValueError("A GetMac usage token is required.")
    connection = HTTPSConnection("usage.getmac.io", timeout=10)
    try:
        connection.request("GET", "/v1/usage", headers={"Authorization": f"Bearer {token}"})
        response = connection.getresponse()
        if response.status != 200:
            raise ValueError(f"GetMac usage returned HTTP {response.status}.")
        return json.loads(response.read())
    finally:
        connection.close()


def check_budget(data, project, now, minutes, limit):
    if not project or data["project_id"] != project:
        raise ValueError("Unexpected GetMac project.")
    start = datetime.fromisoformat(data["billing_period_start"].replace("Z", "+00:00"))
    end = datetime.fromisoformat(data["billing_period_end"].replace("Z", "+00:00"))
    if not start <= now < now + timedelta(minutes=minutes) < end:
        raise ValueError("No current billing period with enough time remaining.")
    used = data["instance_minutes_used"]
    if type(used) is not int or used < 0 or data["instance_minutes_limit"] != 2000:
        raise ValueError("Unexpected GetMac plan or usage.")
    active = data["instance_count_used"]
    if type(active) is not int or active != 0 or data["instance_count_limit"] != 2:
        raise ValueError("Expected two idle GetMac machines.")
    if used + minutes > limit:
        raise ValueError(f"Allowing {minutes} minutes would exceed the {limit}-minute budget.")
    return used


def gh(*args):
    return subprocess.check_output(
        ["gh", *args], text=True, timeout=180 if "--paginate" in args else 30,
        env={k: v for k, v in os.environ.items() if k != "GETMAC_USAGE_TOKEN"},
    ).strip()


def api(path):
    return json.loads(gh("api", f"repos/{REPO}/{path}"))


def variable(name):
    return gh("variable", "get", name, "--repo", REPO, "--json", "value", "--jq", ".value")


def target(name):
    if name == "Release startup on macOS Sequoia":
        return "sequoia", "macos-15", 5
    match = re.fullmatch(r"Accessibility UI audits \(group ([1-4])\)", name)
    if not match:
        raise ValueError("Only accessibility groups and Sequoia startup can use recovery.")
    return "ui-" + match[1], "macos-26", 15


def retry_key(run, job, history, annotations):
    if (run["path"] != ".github/workflows/quality.yml" or run["event"] != "pull_request"
            or run["head_repository"]["full_name"] != REPO or run["status"] != "completed"
            or run["conclusion"] != "failure"):
        raise ValueError("Expected a failed same-repository Quality PR run.")
    key, label, minutes = target(job["name"])
    if (job["run_id"] != run["id"] or job["run_attempt"] != run["run_attempt"]
            or job["head_sha"] != run["head_sha"] or job["labels"] != [label]
            or job["status"] != "completed" or job["conclusion"] != "cancelled"
            or job["runner_id"] != 0 or job["runner_name"] != "" or job["steps"]
            or job["completed_at"] < job["created_at"]):
        raise ValueError("Expected a fresh, unassigned GitHub job in the latest attempt.")
    failures = [item["message"] for item in annotations if item["annotation_level"] == "failure"]
    if failures != [NO_RUNNER]:
        raise ValueError("GitHub did not confirm a runner acquisition failure.")
    # A missing upstream artifact leaves a skipped Sequoia job with a null runner ID.
    same = [item for item in history if item["name"] == job["name"] and item["conclusion"] != "skipped"]
    if not any(item["id"] == job["id"] for item in same) or any(
        item["labels"] != [label] or item["runner_id"] != 0 or item["steps"] for item in same
    ):
        raise ValueError("Job history is missing, already ran tests or already requested GetMac.")
    return f"{run['id']}/{run['run_attempt'] + 1}/{key}", minutes


def job_history(run_id):
    # Large reruns include every step of copied jobs. Smaller pages avoid gateway timeouts.
    pages = json.loads(gh("api", "--paginate", "--slurp",
                          f"repos/{REPO}/actions/runs/{run_id}/jobs?filter=all&per_page=25"))
    history = [item for page in pages for item in page["jobs"]]
    if (not pages or len({item["id"] for item in history}) != len(history)
            or any(page["total_count"] != len(history) for page in pages)):
        raise ValueError("Incomplete job history.")
    return history


def retry(job_id):
    if variable("GETMAC_RECOVERY") != "enabled":
        raise ValueError("GetMac recovery is disabled.")
    job = api(f"actions/jobs/{job_id}")
    history = job_history(job["run_id"])
    run = api(f"actions/runs/{job['run_id']}")
    key, minutes = retry_key(run, job, history, api(f"check-runs/{job_id}/annotations?per_page=100"))
    project = variable("GETMAC_PROJECT_ID")
    used = check_budget(usage(), project, datetime.now(timezone.utc), minutes, RECOVERY_LIMIT)
    print(f"GetMac usage before {key} was {used} minutes.")
    # One exact attempt. A normal subsequent rerun cannot reuse this value.
    try:
        gh("variable", "set", "GETMAC_RETRY", "--repo", REPO, "--body", key)
        gh("api", "--method", "POST", f"repos/{REPO}/actions/jobs/{job_id}/rerun")
    except (OSError, subprocess.SubprocessError, KeyboardInterrupt):
        if variable("GETMAC_RETRY") == key:
            gh("variable", "delete", "GETMAC_RETRY", "--repo", REPO)
        raise
    print(f"{run['html_url']}/attempts/{run['run_attempt'] + 1}")


def report(before):
    run = os.environ["GITHUB_RUN_ID"]
    jobs = api(f"actions/runs/{run}/attempts/1/jobs?per_page=100")["jobs"]
    print(f"## GetMac trial on `{os.environ['GITHUB_SHA']}`\n")
    print("| Job | Runner | Wait (s) | Execution (s) | Result |")
    print("| --- | --- | ---: | ---: | --- |")
    for job in sorted(jobs, key=lambda item: item["name"]):
        if not job["name"].startswith(("GetMac ", "Accessibility UI audits (group ",
                                       "Release startup on macOS Sequoia", "Release app and optimized tests")):
            continue
        if job["conclusion"] == "skipped":
            continue
        created, start, end = (datetime.fromisoformat(job[key].replace("Z", "+00:00"))
                               for key in ("created_at", "started_at", "completed_at"))
        if not job["runner_name"]:
            start = end
        print(f"| [{job['name']}]({job['html_url']}) | {', '.join(job['labels'])} | "
              f"{(start - created).total_seconds():.0f} | {(end - start).total_seconds():.0f} | {job['conclusion']} |")
    print(f"\nProject usage before the trial was {before} minutes.")
    after = usage()
    print(f"Project usage after the trial was {after['instance_minutes_used']} minutes. "
          "Other jobs and the usage cache can affect this comparison.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(required=True, dest="command")
    commands.add_parser("trial").add_argument("suite", choices=TRIAL_MINUTES)
    commands.add_parser("report").add_argument("before", type=int)
    commands.add_parser("retry").add_argument("job_id", type=int)
    args = parser.parse_args()
    if args.command == "retry":
        retry(args.job_id)
    elif args.command == "report":
        report(args.before)
    else:
        used = check_budget(usage(), os.environ["GETMAC_PROJECT_ID"], datetime.now(timezone.utc),
                            TRIAL_MINUTES[args.suite], TRIAL_LIMIT)
        print(f"GetMac used {used} project minutes before the {args.suite} trial.", file=sys.stderr)
        print(f"before={used}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, HTTPException, ValueError, KeyError, TypeError, subprocess.SubprocessError) as error:
        sys.exit(f"GetMac request stopped. {error}")
