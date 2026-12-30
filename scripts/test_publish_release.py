# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import hashlib
from io import BytesIO
import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import call, patch
from urllib.error import HTTPError

from publish_release import (
    ReleaseError, check_public_asset, prepare_review, publish_release, review_digest, verify_build_artifacts,
)
from stage_release import Asset, Candidate


REPO = "fixture/moon-rabbit"
COMMIT = "a" * 40
URL = "https://github.com/fixture/moon-rabbit/releases/tag/v0.3.0"
DMG = Path("moon-rabbit-0.3.0-build-270-arm64-run-10-1.dmg")
CANDIDATE = Candidate(
    "0.3.0", COMMIT, "Reviewed notes",
    Asset(DMG, "b" * 64, ""),
    Asset(Path(f"{DMG.stem}-source.zip"), "c" * 64, ""),
    Asset(Path(f"{DMG.stem}-symbols.zip"), "d" * 64, ""),
    Asset(Path("appcast.xml"), "e" * 64, ""),
)


class PublishReleaseTests(unittest.TestCase):
    def setUp(self):
        for name in ("list_api", "gh", "verify_tag", "verify_build_artifacts", "check_public_asset"):
            mock = patch(f"publish_release.{name}")
            setattr(self, name, mock.start())
            self.addCleanup(mock.stop)

    def release(self, **changes):
        return {
            "author": {"login": "github-actions[bot]"}, "name": "Moon Rabbit 0.3.0",
            "id": 12, "draft": True, "prerelease": False, "immutable": False,
            "tag_name": CANDIDATE.tag, "target_commitish": COMMIT, "html_url": URL,
            "body": f"{CANDIDATE.notes}\n\n{CANDIDATE.marker}\n",
            "assets": [
                {"name": asset.path.name, "digest": f"sha256:{asset.sha256}", "state": "uploaded"}
                for asset in CANDIDATE.assets
            ],
            **changes,
        }

    def test_only_the_completed_signing_run_requests_review(self):
        release = self.release()
        self.list_api.return_value = [release]
        self.verify_build_artifacts.return_value = 42
        self.gh.return_value = json.dumps(release)
        with TemporaryDirectory() as directory:
            output = Path(directory) / "output"
            summary = Path(directory) / "summary"
            with patch.dict(os.environ, GITHUB_OUTPUT=str(output), GITHUB_STEP_SUMMARY=str(summary),
                            SIGNING_NUMBER="11"):
                prepare_review(REPO, "", "43")
                self.assertFalse(output.exists())
                os.environ["SIGNING_NUMBER"] = "10"
                with self.assertRaisesRegex(ReleaseError, "completed signing run"):
                    prepare_review(REPO, "", "43")
                prepare_review(REPO, "", "42")
                self.assertIn(f"digest={review_digest(release)}", output.read_text())
                self.assertIn(COMMIT, summary.read_text())
                self.assertIn(CANDIDATE.app.sha256, summary.read_text())

    def test_changed_draft_cannot_replace_a_waiting_review_after_artifact_checks(self):
        self.list_api.return_value = [self.release()]
        self.verify_build_artifacts.return_value = 42
        with TemporaryDirectory() as directory:
            output = Path(directory) / "output"
            summary = Path(directory) / "summary"
            with patch.dict(os.environ, GITHUB_OUTPUT=str(output), GITHUB_STEP_SUMMARY=str(summary)):
                for change in (dict(draft=False), dict(prerelease=True), dict(name="Updated"), dict(id=13)):
                    self.gh.return_value = json.dumps(self.release(**change))
                    with self.subTest(change=change), self.assertRaisesRegex(ReleaseError, "changed during verification"):
                        prepare_review(REPO, CANDIDATE.tag, "")
                    self.gh.assert_called_with("api", f"repos/{REPO}/releases/12")
                    self.assertFalse(output.exists())
                    self.assertFalse(summary.exists())

    def test_stale_approval_and_rejection_cannot_act_on_a_replacement(self):
        digest = review_digest(self.release())
        for change in (dict(id=13), dict(body=f"New notes\n{CANDIDATE.marker}")):
            self.list_api.return_value = [self.release(**change)]
            for reject in (True, False):
                with self.assertRaisesRegex(ReleaseError, "reviewed draft changed"):
                    publish_release(REPO, CANDIDATE.tag, digest=digest, reject=reject)
        self.gh.assert_not_called()

    @patch("publish_release.discard_draft")
    def test_rejection_only_discards_the_exact_unpublished_workflow_draft(self, discard):
        draft = self.release()
        digest = review_digest(draft)
        self.list_api.return_value = [draft]
        publish_release(REPO, CANDIDATE.tag, digest=digest, reject=True)
        for change in (dict(draft=False), dict(author={"login": "maintainer"})):
            self.list_api.return_value = [draft | change]
            with self.assertRaisesRegex(ReleaseError, "can be discarded"):
                publish_release(REPO, CANDIDATE.tag, digest=digest, reject=True)
        discard.assert_called_once_with(f"repos/{REPO}", draft)
        self.gh.assert_not_called()

    def test_publishes_a_complete_verified_draft_as_latest(self):
        edited = self.release(body=f"Edited notes\r\n\r\n{CANDIDATE.marker}\r\n")
        self.list_api.return_value = [edited, self.release(id=11, draft=False, tag_name="v0.2.1")]
        self.gh.side_effect = [
            json.dumps({"status": "ahead"}),
            json.dumps(edited),
            json.dumps(edited | dict(draft=False, immutable=True)),
        ]

        self.assertEqual(publish_release(REPO, CANDIDATE.tag, digest=review_digest(edited)), URL)

        comparison, refresh, publish = self.gh.call_args_list
        self.assertEqual(refresh.args, ("api", f"repos/{REPO}/releases/12"))
        self.verify_build_artifacts.assert_called_once()
        self.assertEqual(comparison.args, ("api", f"repos/{REPO}/compare/v0.2.1...{COMMIT}"))
        self.assertEqual(publish.args, ("api", f"repos/{REPO}/releases/12", "--method", "PATCH", "--input", "-"))
        self.assertEqual(json.loads(publish.kwargs["input_text"]), {"draft": False, "make_latest": "true"})
        self.assertEqual([call.kwargs["required"] for call in self.verify_tag.call_args_list], [False, True])
        self.assertEqual(self.check_public_asset.call_args_list, [
            call(f"https://github.com/{REPO}/releases/latest/download/appcast.xml", CANDIDATE.appcast.sha256),
            call(f"https://github.com/{REPO}/releases/download/{CANDIDATE.tag}/{DMG}", CANDIDATE.app.sha256),
        ])

    def test_rejects_missing_mismatched_and_unverified_files_before_publishing(self):
        assets = self.release()["assets"]
        for draft, error in (
            (self.release(assets=assets[:-1]), "missing staged assets"),
            (self.release(assets=[*assets[:-1], {**assets[-1], "digest": "sha256:wrong"}]), "checksum"),
            (self.release(body="Handwritten notes"), "missing its signed-build record"),
            (self.release(target_commitish="b" * 40), "different commit"),
        ):
            with self.subTest(error=error), self.assertRaisesRegex(ReleaseError, error):
                self.list_api.return_value = [draft]
                publish_release(REPO, CANDIDATE.tag, digest=review_digest(self.release()))
        self.gh.assert_not_called()
        self.check_public_asset.assert_not_called()

    def test_rejects_older_draft_and_unrelated_commit(self):
        self.list_api.return_value = [self.release(), self.release(id=11, draft=False, tag_name="v0.10.0")]
        with self.assertRaisesRegex(ReleaseError, "must be newer"):
            publish_release(REPO, CANDIDATE.tag, digest=review_digest(self.release()))
        self.gh.assert_not_called()

        self.list_api.return_value[1]["tag_name"] = "v0.2.1"
        self.gh.return_value = json.dumps({"status": "diverged"})
        with self.assertRaisesRegex(ReleaseError, "must follow"):
            publish_release(REPO, CANDIDATE.tag, digest=review_digest(self.release()))
        self.gh.assert_called_once_with("api", f"repos/{REPO}/compare/v0.2.1...{COMMIT}")
        self.check_public_asset.assert_not_called()

    def test_edits_during_verification_prevent_the_publish_request(self):
        self.list_api.return_value = [self.release()]
        self.gh.return_value = json.dumps(self.release(name="Changed while verifying"))
        with self.assertRaisesRegex(ReleaseError, "changed during verification"):
            publish_release(REPO, CANDIDATE.tag, digest=review_digest(self.release()))
        self.gh.assert_called_once_with("api", f"repos/{REPO}/releases/12")

    def test_draft_with_no_independent_build_record_is_never_published(self):
        self.list_api.return_value = [self.release()]
        self.verify_build_artifacts.side_effect = ReleaseError("Missing build")
        with self.assertRaisesRegex(ReleaseError, "Missing build"):
            publish_release(REPO, CANDIDATE.tag, digest=review_digest(self.release()))
        self.gh.assert_not_called()

    def test_retries_verification_without_publishing_again(self):
        self.list_api.return_value = [self.release(draft=False, immutable=True)]
        self.gh.return_value = json.dumps({"id": 12})
        self.assertEqual(publish_release(REPO, CANDIDATE.tag, digest=review_digest(self.release())), URL)
        self.gh.assert_called_once_with("api", f"repos/{REPO}/releases/latest")
        self.verify_build_artifacts.assert_not_called()
        self.assertEqual(self.check_public_asset.call_args_list, [
            call(f"https://github.com/{REPO}/releases/latest/download/appcast.xml", CANDIDATE.appcast.sha256),
            call(f"https://github.com/{REPO}/releases/download/{CANDIDATE.tag}/{DMG}", CANDIDATE.app.sha256),
        ])

    def test_retry_does_not_undo_a_deliberate_change_to_latest(self):
        self.list_api.return_value = [self.release(draft=False, immutable=True)]
        self.gh.return_value = json.dumps({"id": 11})
        self.assertEqual(publish_release(REPO, CANDIDATE.tag, digest=review_digest(self.release())), URL)
        self.gh.assert_called_once_with("api", f"repos/{REPO}/releases/latest")
        self.check_public_asset.assert_not_called()


class BuildArtifactTests(unittest.TestCase):
    run_info = dict(number=10, databaseId=42, conclusion="success", event="workflow_run", headSha=COMMIT)

    def test_requires_a_matching_successful_run(self):
        for change in ({"number": 9}, {"headSha": "d" * 40}, {"conclusion": "failure"}, {"event": "pull_request"}):
            with self.subTest(change=change), patch("publish_release.gh") as gh:
                gh.return_value = json.dumps([self.run_info | change])
                with self.assertRaisesRegex(ReleaseError, "No successful"):
                    verify_build_artifacts(REPO, CANDIDATE)
                self.assertEqual(gh.call_count, 1)

    def test_requires_all_four_unexpired_original_artifacts_across_pages(self):
        assets = [dict(name=a.path.name, digest=f"sha256:{a.sha256}", expired=False) for a in CANDIDATE.assets]
        for change in ({}, {"digest": "sha256:other"}, {"expired": True}, {"name": "other.xml"}):
            with self.subTest(change=change), patch("publish_release.gh") as gh:
                pages = [{"artifacts": assets[:-1]}, {"artifacts": [assets[-1] | change]}]
                gh.side_effect = [json.dumps([self.run_info]), json.dumps(pages)]
                if change:
                    with self.assertRaisesRegex(ReleaseError, "appcast.xml"):
                        verify_build_artifacts(REPO, CANDIDATE)
                else:
                    verify_build_artifacts(REPO, CANDIDATE)
                    self.assertIn("runs/42/artifacts", gh.call_args.args[-1])


class PublicFeedTests(unittest.TestCase):
    def test_retries_a_truncated_multichunk_disk_image(self):
        expected = b"x" * (2 * 1024 * 1024) + b"tail"
        with patch("publish_release.time.sleep"), patch("publish_release.urlopen") as download:
            download.side_effect = [TimeoutError(), BytesIO(expected[:-1]), BytesIO(expected)]
            check_public_asset("https://example.invalid/app.dmg", hashlib.sha256(expected).hexdigest())
        self.assertEqual(download.call_count, 3)

    def test_retries_stale_and_missing_feed_until_digest_matches(self):
        expected = b"verified appcast"
        digest = hashlib.sha256(expected).hexdigest()
        missing = BytesIO(b"Not found")
        with patch("publish_release.time.sleep"), patch("publish_release.urlopen") as download:
            download.side_effect = [BytesIO(b"old feed"), HTTPError("", 404, "", {}, missing), BytesIO(expected)]
            check_public_asset(REPO, digest)
        self.assertEqual(download.call_count, 3)
        self.assertTrue(missing.closed)

    def test_reports_an_error_when_the_feed_does_not_converge(self):
        with patch("publish_release.time.sleep"), patch("publish_release.urlopen") as download:
            download.side_effect = lambda *args, **kwargs: BytesIO(b"old feed")
            with self.assertRaisesRegex(ReleaseError, "does not yet match"):
                check_public_asset(REPO, CANDIDATE.appcast.sha256)
        self.assertEqual(download.call_count, 5)
