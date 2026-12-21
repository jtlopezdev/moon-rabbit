# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

from dataclasses import replace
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
        args = ["stage_release.py", "--baseline", "0.1.0", "--repo", REPO, "--version", "0.1.1", "--commit", COMMIT,
                "--build", "120", "--minimum-macos", "15.0", "--quality-url", "quality", "--run-url", "run"]
        for kind, asset in zip(("app", "source", "symbols", "appcast"), self.candidate.assets):
            args.extend([f"--{kind}", str(asset.path), f"--{kind}-sha256", asset.sha256])
        with patch("sys.argv", args), patch("sys.stdin", StringIO("Changes")), patch("sys.stdout", StringIO()), \
                patch("stage_release.stage_release") as stage:
            main()
        notes = stage.call_args.args[1].notes
        notes_hash = hashlib.sha256(b"Changes").hexdigest()
        self.assertIn(f"<!-- moon-rabbit-notes: {notes_hash} -->", notes)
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
            (self.draft(draft=False), "baseline changed"),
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

    def rolling_drafts(self):
        published = self.draft(draft=False, tag_name="v0.1.0", id=10)
        metadata = dict(updated_at="today", name="Moon Rabbit 0.1.1", author={"login": "github-actions[bot]"})
        stem = "moon-rabbit-0.1.1-build-3-arm64-run-8-1"
        assets = [uploaded(asset, name=name) for asset, name in zip(
            self.candidate.assets, (f"{stem}.dmg", f"{stem}-source.zip", f"{stem}-symbols.zip", "appcast.xml"),
        )]
        old = self.draft(*assets, target_commitish=OTHER_COMMIT,
                         body=self.candidate.marker.replace(COMMIT, OTHER_COMMIT), **metadata)
        new = self.draft(*(uploaded(asset) for asset in self.candidate.assets),
                         id=13, tag_name="staging-app", **metadata)
        return published, old, new

    def test_same_version_replacement_verifies_before_retiring_the_previous_draft(self):
        published, old, new = self.rolling_drafts()
        retired = old | dict(tag_name="superseded-12")
        promoted = new | dict(tag_name=self.candidate.tag)
        self.gh.side_effect = [
            pages(), pages(published, old), '{"status":"ahead"}',
            json.dumps(new | dict(assets=[])), "", "", "", "", json.dumps(new),
            json.dumps(old), json.dumps(retired), json.dumps(new), json.dumps(promoted),
            json.dumps(retired), "",
        ]
        self.assertEqual(stage_release(REPO, self.candidate, baseline="0.1.0"), DRAFT_URL)
        changes = [call.args[-1] for call in self.gh.call_args_list if "PATCH" in call.args]
        self.assertEqual(changes, ["tag_name=superseded-12", "tag_name=v0.1.1"])
        self.gh.assert_called_with("api", f"repos/{REPO}/releases/12", "--method", "DELETE")

    def test_failed_replacement_preserves_old_draft(self):
        published, old, new = self.rolling_drafts()
        self.gh.side_effect = [
            pages(), pages(published, old), '{"status":"ahead"}',
            json.dumps(new | dict(assets=[])), "", "", "", "", json.dumps(new | dict(assets=[])),
        ]
        with self.assertRaisesRegex(ReleaseError, "complete signed build"):
            stage_release(REPO, self.candidate, baseline="0.1.0")
        self.assertFalse(any("PATCH" in call.args or "DELETE" in call.args for call in self.gh.call_args_list))

    def test_concurrent_publication_newer_commit_or_foreign_draft_stops_replacement(self):
        published, old, _ = self.rolling_drafts()
        for prior, error in (
            (old | dict(draft=False), "baseline changed"),
            (old | dict(author={"login": "maintainer"}), "conflicting"),
            (old, "newer or unrelated"),
        ):
            self.gh.reset_mock()
            self.gh.side_effect = [pages(), pages(published, prior), '{"status":"behind"}']
            with self.assertRaisesRegex(ReleaseError, error):
                stage_release(REPO, self.candidate, baseline="0.1.0")
            self.assertFalse(any("--method" in call.args for call in self.gh.call_args_list))

    def test_version_bump_promotes_new_draft_before_removing_the_previous_one(self):
        published, old, new = self.rolling_drafts()
        candidate = replace(self.candidate, version="0.2.0")
        self.gh.side_effect = [
            pages(), pages(published, old, new), '{"status":"ahead"}',
            json.dumps(new), json.dumps(new | dict(tag_name=candidate.tag)), json.dumps(old), "",
        ]
        self.assertEqual(stage_release(REPO, candidate, baseline="0.1.0"), DRAFT_URL)
        writes = [call.args for call in self.gh.call_args_list if "--method" in call.args]
        self.assertEqual(writes, [
            ("api", f"repos/{REPO}/releases/13", "--method", "PATCH", "-f", "tag_name=v0.2.0"),
            ("api", f"repos/{REPO}/releases/12", "--method", "DELETE"),
        ])

    def test_old_signing_attempt_cannot_replace_a_newer_build_of_the_same_commit(self):
        published, old, _ = self.rolling_drafts()
        app = self.asset(self.candidate.app.path.with_name("moon-rabbit-0.1.1-build-3-arm64-run-7-2.dmg"),
                         b"older disk image", "App DMG")
        candidate = replace(self.candidate, commit=OTHER_COMMIT, app=app)
        self.gh.side_effect = [pages(), pages(published, old)]
        with self.assertRaisesRegex(ReleaseError, "newer build"):
            stage_release(REPO, candidate, baseline="0.1.0")
        self.assertEqual(self.gh.call_count, 2)
