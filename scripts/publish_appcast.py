# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import argparse
import base64
from dataclasses import dataclass
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
from tempfile import TemporaryDirectory
import xml.etree.ElementTree as xml

from stage_release import Asset, ReleaseError, gh


ROOT = Path(__file__).resolve().parent.parent
FEED = ROOT / "updates/appcast.xml"
SPARKLE_NS = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
SPARKLE_REPO = "sparkle-project/Sparkle"
SPARKLE_PACKAGE = "Sparkle-for-Swift-Package-Manager.zip"
PACKAGE_LOCK = ROOT / "MoonRabbit.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"


@dataclass(frozen=True)
class Release:
    tag: str
    build: int
    name: str
    size: int
    sha256: str
    notes: str


def select_release(release):
    tag = release["tag_name"]
    if release["draft"] or release["prerelease"] or not release["immutable"]:
        raise ReleaseError("The latest release must be published, stable, and immutable.")
    if not re.fullmatch(r"v(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}", tag):
        raise ReleaseError("The latest release must use a stable semantic version tag.")
    dmgs = [asset for asset in release["assets"] if asset["name"].endswith(".dmg")]
    if len(dmgs) != 1 or dmgs[0]["state"] != "uploaded":
        raise ReleaseError("The release must have exactly one uploaded DMG.")
    dmg, = dmgs
    name = re.fullmatch(
        rf"moon-rabbit-{re.escape(tag[1:])}-build-([1-9][0-9]*)-arm64-run-[0-9]+-[0-9]+\.dmg", dmg["name"],
    )
    digest = re.fullmatch(r"sha256:([a-f0-9]{64})", dmg["digest"] or "")
    if name is None or digest is None or dmg["size"] <= 0:
        raise ReleaseError("The DMG must match the signed workflow filename and have a GitHub SHA-256 digest.")
    return Release(tag, int(name[1]), dmg["name"], dmg["size"], digest[1], release["body"] or "")


def items(path):
    return xml.parse(path).getroot().findall("channel/item")


def current_build(path):
    return max((int(item.findtext(SPARKLE_NS + "version")) for item in items(path)), default=0)


def verify_entry(path, release, expected_url):
    entries = items(path)
    if len(entries) != 1:
        raise ReleaseError("The generated appcast must contain exactly one release.")
    item, = entries
    enclosure = item.find("enclosure")
    if (
        item.findtext(SPARKLE_NS + "version") != str(release.build)
        or item.findtext(SPARKLE_NS + "shortVersionString") != release.tag[1:]
        or enclosure is None
        or enclosure.get("url") != expected_url
        or enclosure.get("length") != str(release.size)
    ):
        raise ReleaseError("The appcast entry does not match the published DMG.")
    signature = enclosure.get(SPARKLE_NS + "edSignature", "")
    if len(base64.b64decode(signature, validate=True)) != 64:
        raise ReleaseError("The appcast does not contain a valid Ed25519 signature field.")
    return signature


def download(repo, tag, name, directory, digest):
    gh("release", "download", tag, "--repo", repo, "--pattern", name, "--dir", str(directory))
    asset = Asset(directory / name, digest, name)
    asset.verify_file()
    return asset.path


def sparkle_tools(directory):
    pins = json.loads(PACKAGE_LOCK.read_text(encoding="utf-8"))["pins"]
    pin = next(item["state"] for item in pins if item["identity"] == "sparkle")
    manifest = gh("api", f"repos/{SPARKLE_REPO}/contents/Package.swift?ref={pin['revision']}", "--jq", ".content")
    checksum = re.search(rb'^let checksum = "([a-f0-9]{64})"$', base64.b64decode(manifest), re.MULTILINE)
    if checksum is None:
        raise ReleaseError("Could not read the binary checksum from the pinned Sparkle manifest.")
    archive = download(SPARKLE_REPO, pin["version"], SPARKLE_PACKAGE, directory, checksum[1].decode())
    tools = directory / "sparkle"
    subprocess.run(["ditto", "-x", "-k", archive, tools], check=True)
    return tools / "bin"


def verify_signature(dmg, signature):
    with (ROOT / "Config/MoonRabbit-Info.plist").open("rb") as info:
        public_key = plistlib.load(info)["SUPublicEDKey"]
    subprocess.run(
        ["swift", ROOT / "scripts/quality/VerifySparkleSignature.swift", public_key, signature, dmg], check=True,
    )


def prepare_feed(repo, release, key, verify_only):
    base_url = f"https://github.com/{repo}/releases"
    download_prefix = f"{base_url}/download/{release.tag}/"
    expected_url = download_prefix + release.name
    live_build = current_build(FEED)
    if live_build > release.build:
        raise ReleaseError("The latest release is older than the update already in the appcast.")
    if live_build == release.build and not verify_only:
        verify_entry(FEED, release, expected_url)
        print(f"{release.tag} already appears in the appcast.")
        return False
    if not key:
        raise ReleaseError("Set the SPARKLE_ED_PRIVATE_KEY secret in the sparkle-publishing environment.")

    with TemporaryDirectory() as temporary:
        directory = Path(temporary)
        updates = directory / "updates"
        updates.mkdir()
        dmg = download(repo, release.tag, release.name, updates, release.sha256)
        dmg.with_suffix(".md").write_text(release.notes, encoding="utf-8")
        tools = sparkle_tools(directory)
        subprocess.run(
            [tools / "generate_appcast", "--ed-key-file", "-", "--maximum-deltas", "0", "--embed-release-notes",
             "--link", f"{base_url}/tag/{release.tag}", "--download-url-prefix", download_prefix, updates],
            input=key + "\n", text=True, check=True,
        )
        appcast = updates / "appcast.xml"
        signature = verify_entry(appcast, release, expected_url)
        verify_signature(dmg, signature)
        print(f"Verified the {release.tag} (build {release.build}) appcast against the published DMG.")
        if verify_only:
            return False
        FEED.write_bytes(appcast.read_bytes())
        return True


def main():
    parser = argparse.ArgumentParser(description="Generate and verify Moon Rabbit’s stable Sparkle feed.")
    parser.add_argument("repo")
    parser.add_argument("--verify-only", action="store_true")
    args = parser.parse_args()
    key = os.environ.pop("SPARKLE_ED_PRIVATE_KEY", "")
    try:
        release = select_release(json.loads(gh("api", f"repos/{args.repo}/releases/latest")))
        changed = prepare_feed(args.repo, release, key, args.verify_only)
        with Path(os.environ["GITHUB_OUTPUT"]).open("a", encoding="utf-8") as output:
            print(f"tag={release.tag}\nchanged={str(changed).lower()}", file=output)
    except (OSError, KeyError, ValueError, ReleaseError, subprocess.CalledProcessError, xml.ParseError) as error:
        sys.exit(str(error))


if __name__ == "__main__":
    main()
