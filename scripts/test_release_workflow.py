# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import hashlib
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from test_quality_workflow import WORKFLOW, run_step


RELEASE = WORKFLOW.with_name("signed-build.yml")
PRODUCTION = WORKFLOW.with_name("production.yml")


class ReleaseWorkflowTests(unittest.TestCase):
    def step(self, name, **changes):
        with TemporaryDirectory() as temporary:
            root = Path(temporary)
            gh = root / "gh"
            gh.write_text("""#!/bin/bash
case "$*" in
  *commits/main*) echo "$HEAD_SHA" ;;
  *--slurp*) echo "$PAGES" ;;
  *compare/*) echo "$STATUS" ;;
  *releases*) echo "$TAGS" ;;
  *) exit 2 ;;
esac
""")
            gh.chmod(0o755)
            output = root / "output"
            output.touch()
            values = dict(
                GITHUB_REPOSITORY="fixture/repo", GITHUB_REF="refs/heads/main",
                GITHUB_EVENT_NAME="workflow_run", GITHUB_OUTPUT=str(output),
                GITHUB_STEP_SUMMARY=str(root / "summary"), PATH=f"{root}:/usr/bin:/bin:/sbin",
                HEAD_SHA="abc", GITHUB_SHA="abc", PAGES="[[]]", STATUS="ahead", TAGS="v0.10.0\nv0.9.0",
            )
            result = run_step(name, workflow=RELEASE, **{**values, **changes})
            return result.returncode, output.read_text()

    def test_candidate_selection(self):
        step = "Select a release candidate"
        self.assertEqual(self.step(step), (0, "proceed=true\n"))
        self.assertEqual(self.step(step, HEAD_SHA="newer"), (0, ""))
        self.assertEqual(self.step(step, GITHUB_REF="refs/heads/feature"), (1, ""))

    def test_only_new_release_notes_replace_the_pending_draft(self):
        step = "Compare with the staged changes"
        digest = hashlib.sha256(b"Fix #42\n\n").hexdigest()
        draft = dict(draft=True, prerelease=False, author={"login": "github-actions[bot]"},
                     tag_name="v0.6.0", body=f"Edited\n<!-- moon-rabbit-notes: {digest} -->")
        values = dict(PAGES=json.dumps([[], [draft]]), VERSION="0.6.0", NOTES="Fix #42\n")
        self.assertEqual(self.step(step, **values), (0, ""))
        for change in (dict(NOTES="Fix #43\nFix #42"), dict(VERSION="0.7.0"), dict(PAGES="[[]]"),
                       dict(GITHUB_EVENT_NAME="workflow_dispatch")):
            self.assertEqual(self.step(step, **(values | change)), (0, "build=true\n"))
        status, output = self.step(step, PAGES="broken")
        self.assertNotEqual(status, 0)
        self.assertEqual(output, "")

    def test_baseline(self):
        step = "Find the highest published stable version"
        self.assertEqual(self.step(step), (0, "version=0.10.0\n"))
        self.assertEqual(self.step(step, STATUS="identical"), (0, ""))
        self.assertEqual(self.step(step, STATUS="diverged"), (1, ""))
        self.assertEqual(self.step(step, TAGS=""), (0, "version=\n"))
        self.assertEqual(self.step(step, TAGS="", GITHUB_EVENT_NAME="workflow_dispatch"), (0, "first=true\nversion=\n"))

    def test_only_classified_user_changes_enable_signing(self):
        step = "Check the proposed release"
        self.assertEqual(self.step(step, LABELS="[]"), (0, ""))
        self.assertEqual(self.step(step, LABELS="[]", GITHUB_EVENT_NAME="workflow_dispatch"), (1, ""))
        self.assertEqual(self.step(step, LABELS="[]", RELEASE_NOTES="## Unclassified changes"), (1, ""))
        self.assertEqual(self.step(step, LABELS="null", VERSION="0.6.0"), (1, ""))
        self.assertEqual(self.step(step, LABELS='["release:minor"]', VERSION="0.6.0"),
                         (0, "ready=true\nversion=0.6.0\n"))

    def test_only_verified_disk_images_reach_notarytool(self):
        with TemporaryDirectory() as directory:
            calls = Path(directory) / "calls"
            for name, body in (
                ("hdiutil", 'echo "$1 $2" >> "$CALLS"\nexit "$VERIFY_STATUS"'),
                ("xcrun", 'echo "$1 $2 $3" >> "$CALLS"\nexit 64'),
            ):
                tool = Path(directory) / name
                tool.write_text(f"#!/bin/bash\n{body}\n")
                tool.chmod(0o755)
            verify = "verify Moon Rabbit.dmg"
            submit = "notarytool submit Moon Rabbit.dmg"
            for status, expected, exit_code in (("1", [verify], 1), ("0", [verify, submit], 64)):
                calls.write_text("")
                result = run_step("Notarize and staple the disk image", workflow=RELEASE, PATH=directory,
                                  RELEASE_DMG="Moon Rabbit.dmg", VERIFY_STATUS=status, CALLS=str(calls),
                                  APPLE_ID="fixture", APPLE_TEAM_ID="fixture", APPLE_NOTARY_PASSWORD="fixture")
                self.assertEqual(calls.read_text().splitlines(), expected)
                self.assertEqual(result.returncode, exit_code, result.stderr)

    def test_automatic_runs_cannot_publish(self):
        workflow = RELEASE.read_text()
        self.assertIn("github.event.workflow_run.head_sha == github.sha", workflow)
        self.assertIn("github.event.workflow_run.event == 'push'", workflow)
        self.assertIn("github.event.workflow_run.conclusion == 'success'", workflow)
        self.assertIn("vars.AUTO_DRAFT_RELEASE == 'true'", workflow)
        self.assertIn("if: needs.quality.outputs.ready == 'true'", workflow)
        self.assertIn("needs: [quality, sign, installed, appcast]", workflow)
        self.assertNotIn("publish_release.py", workflow)
        production = PRODUCTION.read_text()
        self.assertIn("workflows: [Moon Rabbit release]", production)
        self.assertIn("needs: [review, approval]", production)
        self.assertIn("name: production", production)
        self.assertIn("DIGEST: ${{ needs.review.outputs.digest }}", production)
        for file in (workflow, production):
            self.assertIn("concurrency: moon-rabbit-release-writes", file)

    def test_production_requires_a_matching_review_even_if_environment_rules_are_missing(self):
        with TemporaryDirectory() as temporary:
            root = Path(temporary)
            for name, body in (("gh", 'echo "$REVIEWS"'), ("python3", 'echo "$4"')):
                tool = root / name
                tool.write_text(f"#!/bin/bash\n{body}\n")
                tool.chmod(0o755)
            for result, states, expected in (
                ("success", ["approved"], "publish"), ("failure", ["rejected"], "reject"),
                ("failure", ["approved"], ""), ("success", [], ""), ("success", ["rejected"], ""),
                ("success", ["rejected", "approved"], ""), ("success", ["bypassed"], ""),
            ):
                reviews = [dict(state=state, environments=[dict(name="production")]) for state in states]
                reviews.append(dict(state="approved", environments=[dict(name="staging")]))
                run = run_step("Require an explicit production review", workflow=PRODUCTION,
                               PATH=f"{root}:/usr/bin:/bin:/sbin", REVIEWS=json.dumps(reviews), RESULT=result,
                               GITHUB_STEP_SUMMARY=str(root / "summary"))
                self.assertEqual(run.returncode == 0, bool(expected), run)
                if expected:
                    self.assertEqual(run.stdout.strip(), expected)

    def test_transition_feed_matches_the_immutable_v040_asset(self):
        feed = RELEASE.parents[2] / "updates/appcast.xml"
        self.assertEqual(hashlib.sha256(feed.read_bytes()).hexdigest(),
                         "d423add393deb5cc547a07282e5cb6e5c8424ebf0b446a58ff2b80717b1494a4")
