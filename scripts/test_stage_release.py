# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import hashlib
from io import StringIO
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from stage_release import Asset, Candidate, ReleaseError, main, stage_release


REPO = "fixture/moon-rabbit"
COMMIT = "a" * 40
OTHER_COMMIT = "b" * 40
DRAFT_URL = "https://github.com/fixture/moon-rabbit/releases/tag/untagged-fixture"
UPLOAD_URL = "https://uploads.github.com/repos/fixture/moon-rabbit/releases/12/assets"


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
    def test_download_precedes_changes_and_links_to_this_version(self):
        args = ["stage_release.py", "--repo", REPO, "--version", "0.1.1", "--commit", COMMIT,
                "--build", "120", "--minimum-macos", "15.0", "--quality-url", "quality", "--run-url", "run"]
        for kind, asset in zip(("app", "source", "symbols", "appcast"), self.candidate.assets):
            args.extend([f"--{kind}", str(asset.path), f"--{kind}-sha256", asset.sha256])
        with patch("sys.argv", args), patch("sys.stdin", StringIO("Changes")), patch("sys.stdout", StringIO()), \
                patch("stage_release.stage_release") as stage:
            main()
        notes = stage.call_args.args[1].notes
        self.assertTrue(notes.startswith("**[Download Moon Rabbit 0.1.1"))
        self.assertIn(f"https://github.com/{REPO}/releases/download/v0.1.1/app.dmg", notes)
        self.assertLess(notes.index("macOS 15.0"), notes.index("Changes"))

    def setUp(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        directory = Path(temporary.name)
        app = self.asset(directory / "app.dmg", b"notarized disk image", "App DMG")
        source = self.asset(directory / "app-source.zip", b"matching source", "Source ZIP")
        symbols = self.asset(directory / "app-symbols.zip", b"matching symbols", "Symbols ZIP")
        appcast = self.asset(directory / "appcast.xml", b"matching appcast", "Sparkle XML")
        self.candidate = Candidate("0.1.1", COMMIT, "Release notes\n\n- A fix", app, source, symbols, appcast)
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
            "upload_url": UPLOAD_URL + "{?name,label}",
            "assets": list(assets),
            **changes,
        }

    def writes(self):
        return [call for call in self.gh.call_args_list if call.args[2:4] == ("--method", "POST")]

    def upload_arguments(self, asset, encoded_label, content_type="application/octet-stream"):
        return (
            "api", f"{UPLOAD_URL}?name={asset.path.name}&label={encoded_label}", "--method", "POST",
            "--header", f"Content-Type: {content_type}", "--input", str(asset.path),
        )

    def test_creates_unpublished_draft_and_verifies_all_assets(self):
        app, source, symbols, appcast = self.candidate.assets
        draft = self.draft()
        completed = self.draft(*(uploaded(asset) for asset in self.candidate.assets))
        self.gh.side_effect = [pages(), pages(), json.dumps(draft), "", "", "", "", json.dumps(completed)]

        self.assertEqual(stage_release(REPO, self.candidate), DRAFT_URL)
        create, upload_app, upload_source, upload_symbols, upload_appcast = self.writes()
        self.assertEqual(create.args, ("api", f"repos/{REPO}/releases", "--method", "POST", "--input", "-"))
        self.assertEqual(json.loads(create.kwargs["input_text"]), {
            "tag_name": "v0.1.1",
            "target_commitish": COMMIT,
            "name": "Moon Rabbit 0.1.1",
            "body": f"{self.candidate.notes}\n\n{self.candidate.marker}\n",
            "draft": True,
        })
        self.assertEqual(upload_app.args, self.upload_arguments(app, "App+DMG"))
        self.assertEqual(upload_source.args, self.upload_arguments(source, "Source+ZIP"))
        self.assertEqual(upload_symbols.args, self.upload_arguments(symbols, "Symbols+ZIP"))
        self.assertEqual(upload_appcast.args, self.upload_arguments(appcast, "Sparkle+XML", "application/xml"))
        self.gh.assert_called_with("api", f"repos/{REPO}/releases/12")

    def test_resumes_missing_source_without_replacing_other_assets_or_notes(self):
        app, source, symbols, appcast = self.candidate.assets
        partial = self.draft(uploaded(app), uploaded(symbols), uploaded(appcast))
        complete = self.draft(*(uploaded(asset) for asset in self.candidate.assets))
        self.gh.side_effect = [
            pages(), pages(partial), "", json.dumps(complete),
        ]

        self.assertEqual(stage_release(REPO, self.candidate), DRAFT_URL)
        upload, = self.writes()
        self.assertEqual(upload.args, self.upload_arguments(source, "Source+ZIP"))

    def test_reuses_matching_draft_without_writes_and_accepts_matching_annotated_tag(self):
        ref = {"ref": "refs/tags/v0.1.1", "object": {"type": "tag", "sha": "tag-id"}}
        annotated = {"object": {"type": "commit", "sha": COMMIT}}
        draft = self.draft(*(uploaded(asset) for asset in self.candidate.assets))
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
        app, source, symbols, appcast = self.candidate.assets
        partial = self.draft(uploaded(app), uploaded(symbols), uploaded(appcast))
        corrupt = self.draft(uploaded(app), uploaded(source, digest="sha256:different"), uploaded(symbols), uploaded(appcast))
        self.gh.side_effect = [pages(), pages(partial), "", json.dumps(corrupt)]

        with self.assertRaisesRegex(ReleaseError, "does not match"):
            stage_release(REPO, self.candidate)
        self.assertEqual(len(self.writes()), 1)

    def test_verifies_local_bytes_before_accessing_github(self):
        self.candidate.source.path.write_bytes(b"wrong source")
        with self.assertRaisesRegex(ReleaseError, "does not match"):
            stage_release(REPO, self.candidate)
        self.gh.assert_not_called()
