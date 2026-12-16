# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import hashlib
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from test_quality_workflow import WORKFLOW, run_step


RELEASE = WORKFLOW.with_name("signed-build.yml")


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
                GITHUB_STEP_SUMMARY=str(root / "summary"), PATH=f"{root}:/usr/bin:/bin",
                HEAD_SHA="abc", GITHUB_SHA="abc", PAGES="[[]]", STATUS="ahead", TAGS="v0.10.0\nv0.9.0",
            )
            result = run_step(name, workflow=RELEASE, **{**values, **changes})
            return result.returncode, output.read_text()

    def test_candidate_selection(self):
        step = "Select a release candidate"
        self.assertEqual(self.step(step), (0, "proceed=true\n"))
        self.assertEqual(self.step(step, HEAD_SHA="newer"), (0, ""))
        self.assertEqual(self.step(step, PAGES='[[],[{"draft":true,"prerelease":false}]]'), (0, ""))
        self.assertEqual(self.step(step, PAGES='[[{"draft":true,"prerelease":true}]]'), (0, "proceed=true\n"))
        self.assertEqual(self.step(step, GITHUB_REF="refs/heads/feature"), (1, ""))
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

    def test_automatic_runs_cannot_publish(self):
        workflow = RELEASE.read_text()
        self.assertIn("github.event.workflow_run.head_sha == github.sha", workflow)
        self.assertIn("github.event.workflow_run.event == 'push'", workflow)
        self.assertIn("github.event.workflow_run.conclusion == 'success'", workflow)
        self.assertIn("vars.AUTO_DRAFT_RELEASE == 'true'", workflow)
        self.assertIn("if: needs.quality.outputs.ready == 'true'", workflow)
        self.assertIn("needs: [quality, sign, installed, appcast]", workflow)
        self.assertIn("if: github.event_name == 'workflow_dispatch' && inputs.publish_tag != ''",
                      workflow.split("\n  publish:\n")[1])

    def test_transition_feed_matches_the_immutable_v040_asset(self):
        feed = RELEASE.parents[2] / "updates/appcast.xml"
        self.assertEqual(hashlib.sha256(feed.read_bytes()).hexdigest(),
                         "d423add393deb5cc547a07282e5cb6e5c8424ebf0b446a58ff2b80717b1494a4")
