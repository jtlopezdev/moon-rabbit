# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import argparse
import hashlib
import json
import os
import subprocess
import sys
import time
from urllib.error import HTTPError
from urllib.request import urlopen

from stage_release import (
    APPCAST_NAME, ReleaseError, discard_draft, find_release, gh, list_api, stable_version,
    unmatched_assets, verified_candidate, verify_tag,
)


def verify_build_artifacts(repo, candidate):
    # The release body and draft assets can both be edited. Check them against the
    # independent records from the workflow that produced the named DMG.
    number, _ = candidate.signing_attempt
    runs = json.loads(gh(
        "run", "list", "--repo", repo, "--workflow", "signed-build.yml", "--branch", "main",
        "--commit", candidate.commit, "--limit", "100", "--json", "number,databaseId,conclusion,event,headSha",
    ))
    matches = [
        run for run in runs if run["number"] == number and run["headSha"] == candidate.commit
        and run["conclusion"] == "success" and run["event"] in ("workflow_dispatch", "workflow_run")
    ]
    if len(matches) != 1:
        raise ReleaseError(f"No successful main signing run matches {candidate.tag} and its commit.")
    run_id = matches[0]["databaseId"]
    pages = json.loads(gh("api", "--paginate", "--slurp", f"repos/{repo}/actions/runs/{run_id}/artifacts?per_page=100"))
    available = {
        (item["name"], item["digest"]) for page in pages for item in page["artifacts"] if not item["expired"]
    }
    for asset in candidate.assets:
        if (asset.path.name, f"sha256:{asset.sha256}") not in available:
            raise ReleaseError(f"No matching unexpired artifact for {asset.path.name} in signing run {run_id}.")
    return run_id


def check_public_asset(url, digest):
    for delay in (0, 2, 4, 8, 16):
        time.sleep(delay)
        try:
            with urlopen(url, timeout=15) as response:
                checksum = hashlib.sha256()
                for chunk in iter(lambda: response.read(1024 * 1024), b""):
                    checksum.update(chunk)
                if checksum.hexdigest() == digest:
                    return
        except HTTPError as error:
            error.close()
        except OSError:
            pass
    raise ReleaseError(f"{url} does not yet match the staged asset. Rerun publication to verify it.")


def review_digest(release):
    candidate = verified_candidate(release)
    identity = [release["id"], release["name"], candidate.tag, candidate.app.path.name, candidate.notes,
                candidate.marker]
    return hashlib.sha256(json.dumps(identity).encode()).hexdigest()


def confirm_draft(endpoint, digest):
    current = json.loads(gh("api", endpoint))
    if not current["draft"] or current["prerelease"] or review_digest(current) != digest:
        raise ReleaseError("The draft changed during verification. Start a fresh review.")


def prepare_review(repo, tag, signing_run):
    releases = list_api(f"repos/{repo}/releases?per_page=100")
    if signing_run:
        # A successful signing workflow can also be a deliberate no-op.
        drafts = [item for item in releases if item["draft"] and not item["prerelease"]
                  and stable_version(item["tag_name"]) and item["author"]["login"] == "github-actions[bot]"]
        if not drafts:
            return
        if len(drafts) != 1:
            raise ReleaseError("Multiple stable drafts require manual review.")
        tag = drafts[0]["tag_name"]
    if not stable_version(tag):
        raise ReleaseError("Choose a stable tag to review.")
    release = find_release(releases, tag)
    if not release or release["prerelease"] or not release["draft"]:
        raise ReleaseError("Choose an existing stable draft.")
    candidate = verified_candidate(release)
    if signing_run and candidate.signing_attempt[0] != int(os.environ["SIGNING_NUMBER"]):
        return
    run = verify_build_artifacts(repo, candidate)
    if signing_run and str(run) != signing_run:
        raise ReleaseError("The draft does not match the completed signing run.")
    # A slow artifact check must not displace the review for a replacement draft.
    digest = review_digest(release)
    confirm_draft(f"repos/{repo}/releases/{release['id']}", digest)
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
        print(f"## [Review {tag}]({release['html_url']})\n", file=summary)
        print("To publish this build, choose **Review deployments → production → Approve and deploy**. "
              "Rejecting deletes this draft. Cancel the run to keep it.\n", file=summary)
        print(f"Commit `{candidate.commit}` · [Signing run](https://github.com/{repo}/actions/runs/{run})\n",
              file=summary)
        print(f"DMG SHA-256 `{candidate.app.sha256}`\n\n{candidate.notes}", file=summary)
    with open(os.environ["GITHUB_OUTPUT"], "a") as output:
        print(f"tag={tag}\ndigest={digest}\nurl={release['html_url']}", file=output)


def verify_publication(repo, releases, candidate):
    repository = f"repos/{repo}"
    tag = candidate.tag
    version = stable_version(tag)
    published = {
        stable_version(item["tag_name"]): item["tag_name"] for item in releases
        if not item["draft"] and not item["prerelease"] and stable_version(item["tag_name"]) is not None
    }
    if published:
        baseline = max(published)
        if version <= baseline:
            raise ReleaseError(f"Release {tag} must be newer than {published[baseline]}.")
        comparison = f"{repository}/compare/{published[baseline]}...{candidate.commit}"
        if json.loads(gh("api", comparison))["status"] != "ahead":
            raise ReleaseError(f"Release {tag} must follow the commit for {published[baseline]}.")
    verify_build_artifacts(repo, candidate)


def publish_release(repo, tag, *, digest, reject=False):
    if stable_version(tag) is None:
        raise ReleaseError("Enter a stable release tag such as v0.3.0.")
    repository = f"repos/{repo}"
    releases = list_api(f"{repository}/releases?per_page=100")
    release = find_release(releases, tag)
    if release is None or release["prerelease"]:
        raise ReleaseError(f"Release {tag} must be a stable Moon Rabbit draft or an already published stable release.")
    candidate = verified_candidate(release)
    if review_digest(release) != digest:
        raise ReleaseError("The reviewed draft changed. Open the latest review.")
    was_draft = release["draft"]
    if reject:
        if not was_draft or release["author"]["login"] != "github-actions[bot]":
            raise ReleaseError("Only the reviewed workflow draft can be discarded.")
        discard_draft(repository, release)
        return "Discarded the rejected draft."
    verify_tag(repository, tag, candidate.commit, required=not was_draft)
    if was_draft:
        verify_publication(repo, releases, candidate)
        endpoint = f"{repository}/releases/{release['id']}"
        confirm_draft(endpoint, digest)
        release = json.loads(gh(
            "api", endpoint, "--method", "PATCH", "--input", "-",
            input_text=json.dumps({"draft": False, "make_latest": "true"}),
        ))
        verify_tag(repository, tag, candidate.commit, required=True)
    if release["draft"] or not release["immutable"]:
        raise ReleaseError(f"GitHub did not confirm {tag} as a published immutable release.")
    if unmatched_assets(release, candidate):
        raise ReleaseError(f"Published release {tag} is missing staged assets.")
    if not was_draft:
        latest = json.loads(gh("api", f"{repository}/releases/latest"))
        if latest["id"] != release["id"]:
            print(f"{tag} is already published and GitHub has a different Latest release.", file=sys.stderr)
            return release["html_url"]
    base = f"https://github.com/{repo}/releases"
    check_public_asset(f"{base}/latest/download/{APPCAST_NAME}", candidate.appcast.sha256)
    check_public_asset(f"{base}/download/{tag}/{candidate.app.path.name}", candidate.app.sha256)
    return release["html_url"]


def main():
    parser = argparse.ArgumentParser(description="Publish a staged Moon Rabbit release as Latest.")
    parser.add_argument("repo")
    parser.add_argument("action", choices=("review", "publish", "reject"))
    parser.add_argument("--tag", default="")
    parser.add_argument("--signing-run", default="")
    parser.add_argument("--digest", default="")
    args = parser.parse_args()
    try:
        if args.action == "review":
            prepare_review(args.repo, args.tag, args.signing_run)
        elif args.digest:
            print(publish_release(args.repo, args.tag, digest=args.digest, reject=args.action == "reject"))
        else:
            parser.error("A review digest is required.")
    except (OSError, KeyError, ValueError, ReleaseError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))


if __name__ == "__main__":
    main()
