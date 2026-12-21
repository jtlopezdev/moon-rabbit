# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import argparse
from dataclasses import dataclass
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
from urllib.parse import urlencode


APPCAST_NAME = "appcast.xml"


class ReleaseError(Exception):
    pass


@dataclass(frozen=True)
class Asset:
    path: Path
    sha256: str
    label: str

    def verify_file(self):
        checksum = hashlib.sha256()
        with self.path.open("rb") as file:
            for chunk in iter(lambda: file.read(1024 * 1024), b""):
                checksum.update(chunk)
        if checksum.hexdigest() != self.sha256:
            raise ReleaseError(f"{self.path.name} does not match the signed build checksum.")


@dataclass(frozen=True)
class Candidate:
    version: str
    commit: str
    notes: str
    app: Asset
    source: Asset
    symbols: Asset
    appcast: Asset

    @property
    def assets(self):
        return self.app, self.source, self.symbols, self.appcast

    @property
    def tag(self):
        return f"v{self.version}"

    @property
    def signing_attempt(self):
        return tuple(map(int, self.app.path.stem.rsplit("-run-", 1)[1].split("-")))

    @property
    def marker(self):
        # Record the expected bytes before any uploads so an empty draft is safe to resume.
        checksums = " ".join(asset.sha256 for asset in self.assets)
        return f"<!-- moon-rabbit-release: {self.commit} {checksums} -->"


def gh(*args, input_text=None):
    return subprocess.run(
        ["gh", *args], check=True, text=True, input=input_text, stdout=subprocess.PIPE,
    ).stdout


def list_api(endpoint):
    pages = json.loads(gh("api", "--paginate", "--slurp", endpoint))
    return [item for page in pages for item in page]


def verify_tag(repository, tag, commit, *, required=False):
    tag_ref = f"refs/tags/{tag}"
    references = list_api(f"{repository}/git/matching-refs/tags/{tag}?per_page=100")
    target = next((ref["object"] for ref in references if ref["ref"] == tag_ref), None)
    if target is None:
        if required:
            raise ReleaseError(f"Published release {tag} is missing its tag.")
        return
    while target["type"] == "tag":
        annotated_tag = json.loads(gh("api", f"{repository}/git/tags/{target['sha']}"))
        target = annotated_tag["object"]
    if target["type"] != "commit" or target["sha"] != commit:
        raise ReleaseError(f"Tag {tag} points to a different commit.")


def find_release(releases, tag):
    matches = [release for release in releases if release["tag_name"] == tag]
    if len(matches) > 1:
        raise ReleaseError(f"More than one GitHub release uses {tag}.")
    return matches[0] if matches else None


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


def create_draft(repository, candidate, tag):
    # The creation response has the release ID and upload URL before the draft appears in listings.
    body = {
        "tag_name": tag,
        "target_commitish": candidate.commit,
        "name": f"Moon Rabbit {candidate.version}",
        "body": f"{candidate.notes.rstrip()}\n\n{candidate.marker}\n",
        "draft": True,
    }
    response = gh("api", f"{repository}/releases", "--method", "POST", "--input", "-", input_text=json.dumps(body))
    return json.loads(response)


def missing_assets(release, candidate, tag):
    if release["tag_name"] != tag or not release["draft"] or release["prerelease"]:
        raise ReleaseError(f"Release {candidate.tag} is not a stable draft.")
    if release["target_commitish"] != candidate.commit:
        raise ReleaseError(f"Draft {candidate.tag} targets a different commit.")
    if candidate.marker not in (release["body"] or "").splitlines():
        raise ReleaseError(f"Draft {candidate.tag} was created for a different build or outside this workflow.")

    return unmatched_assets(release, candidate)


def unmatched_assets(release, candidate):
    missing = {asset.path.name: asset for asset in candidate.assets}
    for uploaded in release["assets"]:
        expected = missing.pop(uploaded["name"], None)
        if expected is None:
            raise ReleaseError(f"Release {candidate.tag} has an unexpected asset named {uploaded['name']}.")
        if uploaded["state"] != "uploaded" or uploaded["digest"] != f"sha256:{expected.sha256}":
            raise ReleaseError(f"Release asset {expected.path.name} does not match the signed build checksum.")
    return list(missing.values())


def upload_assets(release, assets):
    upload_url = release["upload_url"].removesuffix("{?name,label}")
    for asset in assets:
        query = urlencode({"name": asset.path.name, "label": asset.label})
        content_type = "application/xml" if asset.path.name == APPCAST_NAME else "application/octet-stream"
        gh(
            "api", f"{upload_url}?{query}", "--method", "POST",
            "--header", f"Content-Type: {content_type}", "--input", str(asset.path),
        )


def upload_draft(repository, candidate, releases, tag):
    release = find_release(releases, tag)
    if release is None:
        release = create_draft(repository, candidate, tag)

    pending = missing_assets(release, candidate, tag)
    if pending:
        upload_assets(release, pending)
        release = json.loads(gh("api", f"{repository}/releases/{release['id']}"))
        if missing_assets(release, candidate, tag):
            raise ReleaseError(f"Draft {candidate.tag} does not contain the complete signed build.")
    return release


def check_baseline(releases, baseline):
    published = [item["tag_name"] for item in releases
                 if not item["draft"] and not item["prerelease"] and stable_version(item["tag_name"])]
    latest = max(published, key=stable_version, default="")
    if latest.removeprefix("v") != baseline:
        raise ReleaseError("The published baseline changed during signing. Build again from main.")


def previous_draft(repository, releases, candidate):
    drafts = [item for item in releases if item["draft"] and not item["prerelease"]
              and stable_version(item["tag_name"])]
    if not drafts:
        return None
    if len(drafts) != 1 or drafts[0]["author"]["login"] != "github-actions[bot]":
        raise ReleaseError("Review the conflicting stable drafts before replacing a candidate.")
    draft = drafts[0]
    previous = verified_candidate(draft)
    if previous.commit != candidate.commit:
        comparison = f"{repository}/compare/{previous.commit}...{candidate.commit}"
        if json.loads(gh("api", comparison))["status"] != "ahead":
            raise ReleaseError("A newer or unrelated draft is waiting for review.")
    if previous.tag == candidate.tag and previous.marker == candidate.marker:
        return None
    if previous.commit == candidate.commit and previous.signing_attempt >= candidate.signing_attempt:
        raise ReleaseError("This signing attempt cannot replace a newer build of the same commit.")
    return draft


def unchanged_draft(repository, draft):
    endpoint = f"{repository}/releases/{draft['id']}"
    current = json.loads(gh("api", endpoint))
    fields = ("updated_at", "tag_name", "target_commitish", "body", "name", "prerelease")
    if not current["draft"] or any(current[key] != draft[key] for key in fields):
        raise ReleaseError("The draft changed. Review it before discarding it.")
    return endpoint


def discard_draft(repository, draft):
    gh("api", unchanged_draft(repository, draft), "--method", "DELETE")


def retag_draft(repository, draft, tag):
    updated = json.loads(gh(
        "api", unchanged_draft(repository, draft), "--method", "PATCH", "-f", f"tag_name={tag}",
    ))
    if not updated["draft"] or updated["tag_name"] != tag or updated["id"] != draft["id"]:
        raise ReleaseError("GitHub did not confirm the draft tag change.")
    return updated


def stage_release(repo, candidate, *, baseline=""):
    for asset in candidate.assets:
        asset.verify_file()

    repository = f"repos/{repo}"
    verify_tag(repository, candidate.tag, candidate.commit)
    releases = list_api(f"{repository}/releases?per_page=100")
    check_baseline(releases, baseline)
    # Keep the first, manually built release resumable without replacing any existing draft.
    if not baseline:
        return upload_draft(repository, candidate, releases, candidate.tag)["html_url"]

    previous = previous_draft(repository, releases, candidate)
    # Upload under a build-specific draft tag so a partial upload never replaces a good build.
    temporary = f"staging-{candidate.app.path.stem}"
    if previous is None and find_release(releases, candidate.tag):
        return upload_draft(repository, candidate, releases, candidate.tag)["html_url"]
    staged = upload_draft(repository, candidate, releases, temporary)
    # Keep the previous files recoverable until GitHub confirms promotion.
    if previous and previous["tag_name"] == candidate.tag:
        previous = retag_draft(repository, previous, f"superseded-{previous['id']}")
    release = retag_draft(repository, staged, candidate.tag)
    if missing_assets(release, candidate, candidate.tag):
        raise ReleaseError("The promoted draft is incomplete.")
    if previous:
        discard_draft(repository, previous)
    return release["html_url"]


def main():
    parser = argparse.ArgumentParser(description="Stage a verified Moon Rabbit build as a GitHub release draft.")
    for name in (
        "repo", "commit", "version", "build", "minimum-macos", "quality-url", "run-url",
        "app-sha256", "source-sha256", "symbols-sha256", "appcast-sha256",
    ):
        parser.add_argument(f"--{name}", required=True)
    parser.add_argument("--baseline", required=True)
    parser.add_argument("--app", required=True, type=Path)
    parser.add_argument("--source", required=True, type=Path)
    parser.add_argument("--symbols", required=True, type=Path)
    parser.add_argument("--appcast", required=True, type=Path)
    args = parser.parse_args()
    if args.appcast.name != APPCAST_NAME:
        parser.error(f"The Sparkle asset must be named {APPCAST_NAME}.")
    generated = sys.stdin.read()
    notes_digest = hashlib.sha256(generated.encode()).hexdigest()
    notes = generated.strip() or "First public release of Moon Rabbit."
    download = f"https://github.com/{args.repo}/releases/download/v{args.version}/{args.app.name}"
    notes = (
        f"**[Download Moon Rabbit {args.version} for Apple silicon (.dmg)]({download})** · "
        f"macOS {args.minimum_macos} or later\n\n"
        "Open the disk image and drag **Moon Rabbit.app** onto **Applications**. "
        "Already installed? Choose **Moon Rabbit > Check for Updates…**.\n\n"
        f"{notes}\n\n"
        "## Build details\n\n"
        "The matching source and build scripts are in **Source code and dependencies (.zip)**.\n\n"
        f"- Build `{args.build}` from commit `{args.commit}`. "
        f"[Quality checks]({args.quality_url}) · [Signed build]({args.run_url})\n"
        f"- DMG SHA-256 `{args.app_sha256}`\n"
        f"- Source ZIP SHA-256 `{args.source_sha256}`\n\n"
        f"<!-- moon-rabbit-notes: {notes_digest} -->\n"
    )
    candidate = Candidate(
        args.version, args.commit, notes,
        Asset(args.app, args.app_sha256, "Moon Rabbit for Apple silicon (.dmg)"),
        Asset(args.source, args.source_sha256, "Source code and dependencies (.zip)"),
        Asset(args.symbols, args.symbols_sha256, "Debug symbols (.zip)"),
        Asset(args.appcast, args.appcast_sha256, "Sparkle update feed (.xml)"),
    )
    try:
        print(stage_release(args.repo, candidate, baseline=args.baseline))
    except (OSError, ReleaseError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))


if __name__ == "__main__":
    main()
