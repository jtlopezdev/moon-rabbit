# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import base64
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from publish_appcast import ReleaseError, prepare_feed, select_release, verify_entry


class PublishAppcastTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.feed = Path(directory.name) / "appcast.xml"
        self.repo = "fixture/moon-rabbit"
        self.asset = {
            "name": "moon-rabbit-0.2.0-build-229-arm64-run-6-1.dmg",
            "state": "uploaded",
            "digest": "sha256:" + "a" * 64,
            "size": 42,
        }
        self.release_data = {
            "tag_name": "v0.2.0", "draft": False, "prerelease": False, "immutable": True,
            "assets": [self.asset, {"name": "source.zip"}], "body": "Release notes",
        }
        self.release = select_release(self.release_data)
        self.url = f"https://github.com/{self.repo}/releases/download/v0.2.0/{self.asset['name']}"
        self.signature = base64.b64encode(bytes(64)).decode()

    def write_feed(self, *, build=229, version="0.2.0", url=None, size=42, signature=None):
        self.feed.write_text(
            '<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>'
            f"<sparkle:version>{build}</sparkle:version><sparkle:shortVersionString>{version}</sparkle:shortVersionString>"
            f'<enclosure url="{self.url if url is None else url}" length="{size}" '
            f'sparkle:edSignature="{self.signature if signature is None else signature}"/>'
            '</item></channel></rss>',
            encoding="utf-8",
        )

    def test_selects_the_matching_published_dmg(self):
        self.assertEqual(self.release.tag, "v0.2.0")
        self.assertEqual(self.release.build, 229)
        self.assertEqual(self.release.sha256, "a" * 64)

    def test_requires_a_stable_immutable_release(self):
        for changes in ({"draft": True}, {"prerelease": True}, {"immutable": False}, {"tag_name": "v0.2.0-beta"}):
            with self.subTest(changes=changes), self.assertRaises(ReleaseError):
                select_release({**self.release_data, **changes})

    def test_rejects_ambiguous_or_inconsistent_dmg_metadata(self):
        for assets in (
            [self.asset, self.asset], [{**self.asset, "digest": None}],
            [{**self.asset, "name": "moon-rabbit-0.2.1-build-230-arm64-run-7-1.dmg"}],
            [{**self.asset, "state": "starter"}],
        ):
            with self.subTest(assets=assets), self.assertRaises(ReleaseError):
                select_release({**self.release_data, "assets": assets})

    def test_verifies_the_generated_update_metadata(self):
        self.write_feed()
        self.assertEqual(verify_entry(self.feed, self.release, self.url), self.signature)
        for changes in ({"build": 230}, {"version": "0.3.0"}, {"url": "https://example.com/wrong"},
                        {"size": 43}, {"signature": ""}):
            with self.subTest(changes=changes), self.assertRaises(ReleaseError):
                self.write_feed(**changes)
                verify_entry(self.feed, self.release, self.url)

    def test_rerun_is_a_no_op_for_a_published_build(self):
        self.write_feed()
        with patch("publish_appcast.FEED", self.feed):
            self.assertFalse(prepare_feed(self.repo, self.release, "", verify_only=False))

    def test_does_not_replace_the_feed_with_an_older_build(self):
        self.write_feed(build=230)
        with patch("publish_appcast.FEED", self.feed), self.assertRaisesRegex(ReleaseError, "older than"):
            prepare_feed(self.repo, self.release, "", verify_only=False)
