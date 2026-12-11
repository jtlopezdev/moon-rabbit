# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import base64
import hashlib
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from prepare_appcast import Asset, Release, ReleaseError, prepare_feed, verify_entry


class PrepareAppcastTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.feed = self.root / "appcast.xml"
        self.repo = "fixture/moon-rabbit"
        dmg = self.root / "moon-rabbit-0.2.0-build-229-arm64-run-6-1.dmg"
        dmg.write_bytes(b"notarized disk image")
        self.asset = Asset(dmg, hashlib.sha256(dmg.read_bytes()).hexdigest(), dmg.name)
        self.release = Release("v0.2.0", "229", "15.0", dmg.name, dmg.stat().st_size)
        self.url = f"https://github.com/{self.repo}/releases/download/v0.2.0/{dmg.name}"
        self.signature = base64.b64encode(bytes(64)).decode()

    def write_feed(self, path, *, build="229", version="0.2.0", url=None, size=None, signature=None,
                   minimum_macos="15.0", architecture="arm64"):
        path.write_text(
            '<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>'
            f"<sparkle:version>{build}</sparkle:version><sparkle:shortVersionString>{version}</sparkle:shortVersionString>"
            f"<sparkle:minimumSystemVersion>{minimum_macos}</sparkle:minimumSystemVersion>"
            f"<sparkle:hardwareRequirements>{architecture}</sparkle:hardwareRequirements>"
            f'<enclosure url="{self.url if url is None else url}" length="{self.release.size if size is None else size}" '
            f'sparkle:edSignature="{self.signature if signature is None else signature}"/>'
            '</item></channel></rss>',
            encoding="utf-8",
        )

    def test_verifies_generated_metadata(self):
        self.write_feed(self.feed)
        self.assertEqual(verify_entry(self.feed, self.release, self.url), self.signature)
        for changes in (
            {"build": "230"}, {"version": "0.3.0"}, {"url": "https://example.com/wrong"},
            {"size": 43}, {"signature": ""}, {"minimum_macos": "26.0"}, {"architecture": "x86_64"},
        ):
            with self.subTest(changes=changes), self.assertRaises(ReleaseError):
                self.write_feed(self.feed, **changes)
                verify_entry(self.feed, self.release, self.url)

    def test_generates_feed_from_the_notarized_bytes_and_verifies_before_handoff(self):
        def generate(arguments, **options):
            updates = arguments[-1]
            self.assertEqual(options["input"], "test-key\n")
            self.assertEqual((updates / self.release.name).read_bytes(), self.asset.path.read_bytes())
            self.assertEqual((updates / self.release.name).with_suffix(".md").read_text(), "Release notes")
            self.write_feed(updates / "appcast.xml")

        with patch("prepare_appcast.sparkle_tools", return_value=self.root), \
             patch("prepare_appcast.subprocess.run", side_effect=generate), \
             patch("prepare_appcast.verify_signature") as verify:
            verify.side_effect = subprocess.CalledProcessError(1, "verify")
            with self.assertRaises(subprocess.CalledProcessError):
                prepare_feed(self.repo, self.release, self.asset, "Release notes", "test-key", self.feed)
            self.assertFalse(self.feed.exists())

            verify.side_effect = None
            prepare_feed(self.repo, self.release, self.asset, "Release notes", "test-key", self.feed)
            self.assertEqual(verify.call_args.args[1], self.signature)
        self.assertEqual(verify_entry(self.feed, self.release, self.url), self.signature)

    def test_rejects_corrupt_artifact_before_running_sparkle(self):
        self.asset.path.write_bytes(b"wrong DMG")
        with patch("prepare_appcast.sparkle_tools") as tools, self.assertRaisesRegex(ReleaseError, "checksum"):
            prepare_feed(self.repo, self.release, self.asset, "Release notes", "test-key", self.feed)
        tools.assert_not_called()
