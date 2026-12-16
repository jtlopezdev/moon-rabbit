# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import time
from urllib.error import HTTPError
from urllib.request import urlopen

from stage_release import (
    APPCAST_NAME, Asset, Candidate, ReleaseError, find_release, gh, list_api, unmatched_assets, verify_tag,
)


def stable_version(tag):
    number = r"(0|[1-9][0-9]*)"
    matched = re.fullmatch(rf"v{number}[.]{number}[.]{number}", tag)
    return tuple(map(int, matched.groups())) if matched else None


def verified_candidate(release):
    tag = release["tag_name"]
    body = release["body"] or ""
    pattern = re.compile(r"<!-- moon-rabbit-release: ([a-f0-9]{40}(?: [a-f0-9]{64}){4}) -->")
    markers = [match[1] for line in body.splitlines() if (match := pattern.fullmatch(line))]
    if len(markers) != 1:
        raise ReleaseError(f"Release {tag} is missing its signed-build record.")
    commit, app, source, symbols, appcast = markers[0].split()
    if release["draft"] and release["target_commitish"] != commit:
        raise ReleaseError(f"Draft {tag} targets a different commit.")

    prefix = rf"moon-rabbit-{re.escape(tag[1:])}-build-[1-9][0-9]*-arm64-run-[0-9]+-[0-9]+"
    dmgs = [asset["name"] for asset in release["assets"] if re.fullmatch(rf"{prefix}[.]dmg", asset["name"])]
    if len(dmgs) != 1:
        raise ReleaseError(f"Release {tag} must contain one notarized DMG.")
    dmg = Path(dmgs[0])
    candidate = Candidate(
        tag[1:], commit, body,
        Asset(dmg, app, ""),
        Asset(Path(f"{dmg.stem}-source.zip"), source, ""),
        Asset(Path(f"{dmg.stem}-symbols.zip"), symbols, ""),
        Asset(Path(APPCAST_NAME), appcast, ""),
    )
    if unmatched_assets(release, candidate):
        raise ReleaseError(f"Release {tag} is missing staged assets.")
    return candidate


def verify_build_artifacts(repo, candidate):
    # The release body and draft assets can both be edited. Check them against the
    # independent records from the workflow that produced the named DMG.
    number = candidate.app.path.stem.rsplit("-run-", 1)[1].split("-")[0]
    runs = json.loads(gh(
        "run", "list", "--repo", repo, "--workflow", "signed-build.yml", "--branch", "main",
        "--commit", candidate.commit, "--limit", "100", "--json", "number,databaseId,conclusion,event,headSha",
    ))
    matches = [
        run for run in runs if str(run["number"]) == number and run["headSha"] == candidate.commit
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


def publish_release(repo, tag):
    version = stable_version(tag)
    if version is None:
        raise ReleaseError("Enter a stable release tag such as v0.3.0.")
    repository = f"repos/{repo}"
    releases = list_api(f"{repository}/releases?per_page=100")
    release = find_release(releases, tag)
    if release is None or release["prerelease"]:
        raise ReleaseError(f"Release {tag} must be a stable Moon Rabbit draft or an already published stable release.")
    candidate = verified_candidate(release)
    was_draft = release["draft"]
    verify_tag(repository, tag, candidate.commit, required=not was_draft)
    if was_draft:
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
        release = json.loads(gh(
            "api", f"{repository}/releases/{release['id']}", "--method", "PATCH", "--input", "-",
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
    parser.add_argument("tag")
    args = parser.parse_args()
    try:
        print(publish_release(args.repo, args.tag))
    except (OSError, KeyError, ValueError, ReleaseError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))


if __name__ == "__main__":
    main()
