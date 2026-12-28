# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Choose a provider before queuing any Macs. GitHub supplies the read-only job token."""

from datetime import datetime, timedelta, timezone
from http.client import HTTPSConnection
import json
import math
import os


LIMIT = 1500
# Debug, Release, Moon Prism, planner, four groups, mutation and startup, plus rounding.
RESERVE = 25 + 35 + 10 + 15 + 4 * 15 + 15 + 5 + 10


def timestamp(value):
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


def congested(job, now):
    if not {"macos-26", "macos-15"}.intersection(job["labels"]) or job["conclusion"] == "skipped":
        return False
    # Unassigned jobs can report started_at equal to created_at, even after cancellation.
    acquired = job["started_at"] if job["runner_id"] else job["completed_at"]
    end = timestamp(acquired) if acquired else now
    return end >= now - timedelta(hours=2) and end - timestamp(job["created_at"]) >= timedelta(minutes=5)


def minutes(jobs):
    # A running workflow can still spawn its UI groups and Sequoia check.
    if not any(job["name"] == "quality" and job["status"] == "completed" for job in jobs):
        return RESERVE
    total = 0
    for job in jobs:
        if not {"getmac-tahoe", "getmac-sequoia"}.intersection(job["labels"]) or not job["runner_id"]:
            continue
        seconds = (timestamp(job["completed_at"]) - timestamp(job["started_at"])).total_seconds()
        total += math.ceil(max(0, seconds) / 60) + 1
    return total


def choose(get, current, now):
    recent = get("workflows/quality.yml/runs?per_page=8")["workflow_runs"]
    if not any(congested(job, now) for run in recent if run["id"] != current
               for job in get(f"runs/{run['id']}/jobs?per_page=100")["jobs"]):
        return False

    history = get("artifacts?name=quality-getmac&per_page=100")
    if history["total_count"] != len(history["artifacts"]):
        return False
    used = 0
    for marker in history["artifacts"]:
        if timestamp(marker["created_at"]) < now - timedelta(days=31):
            continue
        run = marker["workflow_run"]["id"]
        attempt = get(f"runs/{run}/attempts/1/jobs?per_page=100")
        if attempt["total_count"] != len(attempt["jobs"]):
            return False
        used += minutes(attempt["jobs"])
        if used + RESERVE > LIMIT:
            return False
    print(f"Recent GitHub Mac queue exceeded five minutes. Estimated {used} + {RESERVE} of {LIMIT} minutes.")
    return True


def main():
    connection = HTTPSConnection("api.github.com", timeout=5)

    def get(path):
        connection.request("GET", f"/repos/{os.environ['GITHUB_REPOSITORY']}/actions/{path}", headers={
            "Authorization": "Bearer " + os.environ["GH_TOKEN"], "User-Agent": "moon-rabbit-quality",
        })
        response = connection.getresponse()
        if response.status != 200:
            raise RuntimeError(f"Actions history returned HTTP {response.status}")
        return json.loads(response.read())

    try:
        if choose(get, int(os.environ["GITHUB_RUN_ID"]), datetime.now(timezone.utc)):
            with open(os.environ["GITHUB_OUTPUT"], "a") as output:
                print("getmac=true", file=output)
    finally:
        connection.close()


if __name__ == "__main__":
    main()
