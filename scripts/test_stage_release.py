# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import hashlib
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from stage_release import Asset, Candidate, ReleaseError, stage_release


REPO = "fixture/moon-rabbit"
COMMIT = "a" * 40
OTHER_COMMIT = "b" * 40
DRAFT_URL = "https://github.com/fixture/moon-rabbit/releases/tag/untagged-fixture"


def pages(*items):
    return json.dumps([list(items)])


def uploaded(asset, **changes):
    return {
        "name": asset.path.name,
        "digest": f"sha256:{asset.sha256}",
        "state": "uploaded",
        **changes,
    }


class StageReleaseTests(unittest.TestCase):
    def setUp(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        directory = Path(temporary.name)
        app = self.asset(directory / "app.dmg", b"notarized disk image", "App DMG")
        symbols = self.asset(directory / "app-symbols.zip", b"matching symbols", "Symbols ZIP")
        self.candidate = Candidate("0.1.1", COMMIT, "Release notes\n\n- A fix", app, symbols)
        mock_gh = patch("stage_release.gh")
        self.gh = mock_gh.start()
        self.addCleanup(mock_gh.stop)

    def asset(self, path, content, label):
        path.write_bytes(content)
        return Asset(path, hashlib.sha256(content).hexdigest(), label)

    def draft(self, *assets, **changes):
        return {
            "id": 12,
            "tag_name": self.candidate.tag,
            "draft": True,
            "prerelease": False,
            "target_commitish": COMMIT,
            "body": f"Edited notes\n\n{self.candidate.marker}\n",
            "html_url": DRAFT_URL,
            "assets": list(assets),
            **changes,
        }

    def writes(self):
        return [call for call in self.gh.call_args_list if call.args[:1] == ("release",)]

    def test_creates_unpublished_draft_and_verifies_both_assets(self):
        app, symbols = self.candidate.app, self.candidate.symbols
        draft = self.draft()
        completed = self.draft(uploaded(app), uploaded(symbols))
        self.gh.side_effect = [pages(), pages(), DRAFT_URL, pages(draft), "", json.dumps(completed)]

        self.assertEqual(stage_release(REPO, self.candidate), DRAFT_URL)
        create, upload = self.writes()
        self.assertEqual(create.args, (
            "release", "create", "v0.1.1", "--repo", REPO, "--draft", "--target", COMMIT,
            "--title", "Moon Rabbit 0.1.1", "--notes-file", "-",
        ))
        self.assertEqual(create.kwargs["input_text"], f"{self.candidate.notes}\n\n{self.candidate.marker}\n")
        self.assertEqual(upload.args, (
            "release", "upload", "v0.1.1", f"{app.path}#App DMG", f"{symbols.path}#Symbols ZIP", "--repo", REPO,
        ))
        self.gh.assert_called_with("api", f"repos/{REPO}/releases/12")

    def test_resumes_partial_upload_without_replacing_the_existing_asset_or_notes(self):
        app, symbols = self.candidate.app, self.candidate.symbols
        self.gh.side_effect = [
            pages(), pages(self.draft(uploaded(app))), "", json.dumps(self.draft(uploaded(app), uploaded(symbols))),
        ]

        self.assertEqual(stage_release(REPO, self.candidate), DRAFT_URL)
        upload, = self.writes()
        self.assertEqual(upload.args, ("release", "upload", "v0.1.1", f"{symbols.path}#Symbols ZIP", "--repo", REPO))

    def test_reuses_matching_draft_without_writes_and_accepts_matching_annotated_tag(self):
        ref = {"ref": "refs/tags/v0.1.1", "object": {"type": "tag", "sha": "tag-id"}}
        annotated = {"object": {"type": "commit", "sha": COMMIT}}
        draft = self.draft(uploaded(self.candidate.app), uploaded(self.candidate.symbols))
        self.gh.side_effect = [pages(ref), json.dumps(annotated), pages(draft)]

        self.assertEqual(stage_release(REPO, self.candidate), DRAFT_URL)
        self.assertEqual(self.writes(), [])

    def test_rejects_wrong_tag_before_touching_the_draft(self):
        ref = {"ref": "refs/tags/v0.1.1", "object": {"type": "commit", "sha": OTHER_COMMIT}}
        self.gh.side_effect = [pages(ref)]

        with self.assertRaisesRegex(ReleaseError, "points to a different commit"):
            stage_release(REPO, self.candidate)
        self.assertEqual(self.writes(), [])

    def test_rejects_conflicting_drafts_and_assets_without_writes(self):
        app = self.candidate.app
        for release, message in (
            (self.draft(draft=False), "not a stable draft"),
            (self.draft(prerelease=True), "not a stable draft"),
            (self.draft(target_commitish=OTHER_COMMIT), "targets a different commit"),
            (self.draft(body="Only manually written notes"), "different build or outside this workflow"),
            (self.draft(uploaded(app, name="old-app.zip")), "has an unexpected asset"),
            (self.draft(uploaded(app, digest="sha256:different")), "does not match"),
            (self.draft(uploaded(app, state="starter")), "does not match"),
        ):
            with self.subTest(release=release):
                self.gh.reset_mock()
                self.gh.side_effect = [pages(), pages(release)]
                with self.assertRaisesRegex(ReleaseError, message):
                    stage_release(REPO, self.candidate)
                self.assertEqual(self.writes(), [])

    def test_rejects_duplicate_releases_without_writes(self):
        self.gh.side_effect = [pages(), pages(self.draft(), self.draft(id=13))]
        with self.assertRaisesRegex(ReleaseError, "More than one GitHub release"):
            stage_release(REPO, self.candidate)
        self.assertEqual(self.writes(), [])

    def test_checks_uploaded_digests_before_reporting_success(self):
        app, symbols = self.candidate.app, self.candidate.symbols
        corrupt = self.draft(uploaded(app), uploaded(symbols, digest="sha256:different"))
        self.gh.side_effect = [pages(), pages(self.draft()), "", json.dumps(corrupt)]

        with self.assertRaisesRegex(ReleaseError, "does not match"):
            stage_release(REPO, self.candidate)
        self.assertEqual(len(self.writes()), 1)

    def test_verifies_local_bytes_before_accessing_github(self):
        self.candidate.symbols.path.write_bytes(b"wrong symbols")
        with self.assertRaisesRegex(ReleaseError, "does not match"):
            stage_release(REPO, self.candidate)
        self.gh.assert_not_called()
