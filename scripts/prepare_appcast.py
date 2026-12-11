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
from shutil import copy2
import subprocess
import sys
from tempfile import TemporaryDirectory
import xml.etree.ElementTree as xml

from stage_release import APPCAST_NAME, Asset, ReleaseError, gh


ROOT = Path(__file__).resolve().parent.parent
SPARKLE_NS = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
SPARKLE_REPO = "sparkle-project/Sparkle"
SPARKLE_PACKAGE = "Sparkle-for-Swift-Package-Manager.zip"
PACKAGE_LOCK = ROOT / "MoonRabbit.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"


@dataclass(frozen=True)
class Release:
    tag: str
    build: str
    minimum_macos: str
    name: str
    size: int


def verify_entry(path, release, expected_url):
    entries = xml.parse(path).getroot().findall("channel/item")
    if len(entries) != 1:
        raise ReleaseError("The generated appcast must contain exactly one release.")
    item, = entries
    enclosure = item.find("enclosure")
    if (
        item.findtext(SPARKLE_NS + "version") != release.build
        or item.findtext(SPARKLE_NS + "shortVersionString") != release.tag[1:]
        or item.findtext(SPARKLE_NS + "minimumSystemVersion") != release.minimum_macos
        or item.findtext(SPARKLE_NS + "hardwareRequirements") != "arm64"
        or enclosure is None
        or enclosure.get("url") != expected_url
        or enclosure.get("length") != str(release.size)
    ):
        raise ReleaseError("The appcast entry does not match the notarized DMG.")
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


def prepare_feed(repo, release, asset, notes, key, destination):
    if not key:
        raise ReleaseError("Set SPARKLE_ED_PRIVATE_KEY in the sparkle-publishing environment.")
    asset.verify_file()
    base_url = f"https://github.com/{repo}/releases"
    download_prefix = f"{base_url}/download/{release.tag}/"
    with TemporaryDirectory() as temporary:
        directory = Path(temporary)
        updates = directory / "updates"
        updates.mkdir()
        dmg = updates / release.name
        copy2(asset.path, dmg)
        dmg.with_suffix(".md").write_text(notes, encoding="utf-8")
        tools = sparkle_tools(directory)
        subprocess.run(
            [tools / "generate_appcast", "--ed-key-file", "-", "--maximum-deltas", "0", "--embed-release-notes",
             "--link", f"{base_url}/tag/{release.tag}", "--download-url-prefix", download_prefix, updates],
            input=key + "\n", text=True, check=True,
        )
        appcast = updates / APPCAST_NAME
        signature = verify_entry(appcast, release, download_prefix + release.name)
        verify_signature(dmg, signature)
        copy2(appcast, destination)
        print(f"Verified the {release.tag} (build {release.build}) appcast against the notarized DMG.")


def main():
    parser = argparse.ArgumentParser(description="Prepare the Sparkle appcast for a notarized Moon Rabbit DMG.")
    for name in ("repo", "version", "build", "minimum-macos", "app-sha256"):
        parser.add_argument(f"--{name}", required=True)
    parser.add_argument("--app", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    key = os.environ.pop("SPARKLE_ED_PRIVATE_KEY", "")
    try:
        release = Release(f"v{args.version}", args.build, args.minimum_macos, args.app.name, args.app.stat().st_size)
        asset = Asset(args.app, args.app_sha256, args.app.name)
        notes = sys.stdin.read().strip() or "First public release of Moon Rabbit."
        prepare_feed(args.repo, release, asset, notes, key, args.output)
    except (OSError, KeyError, ValueError, ReleaseError, subprocess.CalledProcessError, xml.ParseError) as error:
        sys.exit(str(error))


if __name__ == "__main__":
    main()
