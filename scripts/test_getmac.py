# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

from contextlib import redirect_stdout
from datetime import datetime, timezone
from io import StringIO
import json
import os
import subprocess
import unittest
from unittest.mock import patch

import getmac


NOW = datetime(2026, 12, 21, tzinfo=timezone.utc)
USAGE = dict(project_id="rabbit", billing_period_start="2026-12-01T00:00:00Z",
             billing_period_end="2027-01-01T00:00:00Z", instance_minutes_limit=2000,
             instance_minutes_used=50, instance_count_limit=2, instance_count_used=0)
RUN = dict(id=25, run_attempt=3, status="completed", event="pull_request", conclusion="failure",
           path=".github/workflows/quality.yml", head_sha="abc", html_url="https://example.com/run",
           head_repository={"full_name": getmac.REPO})
JOB = dict(id=26, run_id=25, run_attempt=3, status="completed", conclusion="cancelled",
           name="Accessibility UI audits (group 2)", labels=["macos-26"], head_sha="abc",
           created_at="2026-12-21T00:00:00Z", started_at="2026-12-21T00:00:00Z",
           completed_at="2026-12-21T00:15:00Z", runner_id=0, runner_name="", steps=[], html_url="job")
ANNOTATIONS = [dict(annotation_level="failure", message=getmac.NO_RUNNER)]


class BudgetTests(unittest.TestCase):
    def test_reserves_the_whole_job_timeout(self):
        for minutes, limit in [(100, 150), (15, 1500), (5, 1500)]:
            used = limit - minutes
            self.assertEqual(getmac.check_budget(dict(USAGE, instance_minutes_used=used),
                                                 "rabbit", NOW, minutes, limit), used)
            with self.assertRaises(ValueError):
                getmac.check_budget(dict(USAGE, instance_minutes_used=used + 1), "rabbit", NOW, minutes, limit)

    def test_rejects_wrong_plan_stale_or_missing_usage_and_busy_project(self):
        for changes in [dict(project_id="other"), dict(instance_minutes_limit=100), dict(instance_count_limit=1),
                        dict(instance_count_used=1), dict(instance_minutes_used=-1), dict(instance_minutes_used=False),
                        dict(instance_minutes_used="50"), dict(billing_period_start="2027-01-01T00:00:00Z"),
                        dict(billing_period_end="2026-12-21T00:15:00Z")]:
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                getmac.check_budget(USAGE | changes, "rabbit", NOW, 15, 1500)
        with self.assertRaises(KeyError):
            getmac.check_budget({}, "rabbit", NOW, 15, 1500)

    @patch.dict(os.environ, GETMAC_USAGE_TOKEN="fixture")
    @patch("getmac.HTTPSConnection")
    def test_usage_rejects_error_and_redirect_without_forwarding_credentials(self, connection):
        response = connection.return_value.getresponse.return_value
        for response.status in (302, 401, 429, 500):
            with self.assertRaises(ValueError):
                getmac.usage()
        response.status = 200
        response.read.return_value = json.dumps(USAGE)
        self.assertEqual(getmac.usage(), USAGE)
        self.assertEqual(connection.return_value.request.call_count, 5)
        self.assertEqual(connection.return_value.close.call_count, 5)


class RecoveryTests(unittest.TestCase):
    @patch("getmac.gh")
    def test_requires_every_history_page_and_distinct_ids(self, gh):
        first = dict(total_count=2, jobs=[JOB])
        second = dict(total_count=2, jobs=[dict(JOB, id=27)])
        for pages in ([], [first], [first, first], [first, dict(second, total_count=3)]):
            gh.return_value = json.dumps(pages)
            with self.assertRaises(ValueError):
                getmac.job_history(25)
        gh.return_value = json.dumps([first, second])
        self.assertEqual(getmac.job_history(25), [JOB, dict(JOB, id=27)])

    @patch("getmac.gh", return_value="disabled")
    def test_kill_switch_stops_before_writes(self, gh):
        with self.assertRaises(ValueError):
            getmac.retry(26)
        gh.assert_called_once()

    def test_binds_next_attempt_to_one_group_or_startup(self):
        self.assertEqual(getmac.retry_key(RUN, JOB, [JOB], ANNOTATIONS), ("25/4/ui-2", 15))
        startup = dict(JOB, name="Release startup on macOS Sequoia", labels=["macos-15"])
        skipped = dict(startup, id=12, run_attempt=1, conclusion="skipped", runner_id=None, runner_name=None)
        self.assertEqual(getmac.retry_key(RUN, startup, [skipped, JOB, startup], ANNOTATIONS), ("25/4/sequoia", 5))

    def test_refuses_untrusted_wrong_or_outdated_runs(self):
        for change in [dict(event="push"), dict(event="workflow_dispatch"), dict(path="release.yml"),
                       dict(head_repository={"full_name": "fork/repo"}), dict(status="queued"),
                       dict(conclusion="cancelled"), dict(run_attempt=4), dict(id=42), dict(head_sha="changed")]:
            with self.subTest(change=change), self.assertRaises(ValueError):
                getmac.retry_key(RUN | change, JOB, [JOB], ANNOTATIONS)

    def test_requires_an_unassigned_job_and_positive_acquisition_evidence(self):
        for change in [dict(name="Release app and optimized tests"), dict(name="Accessibility UI audits (group 5)"),
                       dict(runner_id=1), dict(runner_name="Mac"), dict(steps=["setup"]), dict(conclusion="failure"),
                       dict(labels=["getmac-tahoe"]), dict(created_at="2026-12-21T01:00:00Z")]:
            with self.subTest(change=change), self.assertRaises(ValueError):
                job = JOB | change
                getmac.retry_key(RUN, job, [job], ANNOTATIONS)
        for annotations in [[], [dict(annotation_level="notice", message=getmac.NO_RUNNER)],
                            ANNOTATIONS + [dict(annotation_level="failure", message="test failure")]]:
            with self.assertRaises(ValueError):
                getmac.retry_key(RUN, JOB, [JOB], annotations)

    def test_prevents_second_getmac_attempt_and_switching_providers_after_tests_started(self):
        for history in [[], [dict(JOB, id=1)], [JOB, dict(JOB, id=1, labels=["getmac-tahoe"])],
                        [JOB, dict(JOB, id=1, steps=["test"])], [JOB, dict(JOB, id=1, runner_id=100)]]:
            with self.assertRaises(ValueError):
                getmac.retry_key(RUN, JOB, history, ANNOTATIONS)

    def request(self, post_error=False, denied=False):
        self.writes = []
        key = "25/4/ui-2"

        def github(*args):
            if args[:2] == ("variable", "get"):
                return dict(GETMAC_RECOVERY="enabled", GETMAC_RETRY=key, GETMAC_PROJECT_ID="rabbit")[args[2]]
            if "--paginate" in args:
                return json.dumps([dict(total_count=1, jobs=[JOB])])
            if args[:2] == ("api", "--method") and post_error:
                raise subprocess.CalledProcessError(1, "gh")
            self.writes.append(args)

        with patch("getmac.gh", side_effect=github), patch("getmac.api", side_effect=[JOB, RUN, ANNOTATIONS]), \
                patch("getmac.usage", side_effect=TimeoutError if denied else None), \
                patch("getmac.check_budget", return_value=0), redirect_stdout(StringIO()):
            getmac.retry(26)

    def test_usage_failure_never_arms_a_retry(self):
        with self.assertRaises(TimeoutError):
            self.request(denied=True)
        self.assertEqual(self.writes, [])

    def test_requests_only_the_checked_job_and_disarms_on_error(self):
        self.request()
        self.assertEqual(self.writes, [
            ("variable", "set", "GETMAC_RETRY", "--repo", getmac.REPO, "--body", "25/4/ui-2"),
            ("api", "--method", "POST", f"repos/{getmac.REPO}/actions/jobs/26/rerun"),
        ])
        with self.assertRaises(subprocess.CalledProcessError):
            self.request(post_error=True)
        self.assertEqual(self.writes[-1], ("variable", "delete", "GETMAC_RETRY", "--repo", getmac.REPO))

    @patch.dict(os.environ, GITHUB_RUN_ID="25", GITHUB_SHA="abc")
    def test_report_separates_waiting_from_execution_including_unassigned_jobs(self):
        other = dict(JOB, name="GetMac accessibility (group 2)", runner_name="Mac", labels=["getmac-tahoe"],
                     started_at="2026-12-21T00:01:00Z", conclusion="success")
        with patch("getmac.api", return_value={"jobs": [JOB, other]}), patch("getmac.usage", return_value=USAGE), \
                redirect_stdout(StringIO()) as output:
            getmac.report(20)
        self.assertIn("macos-26 | 900 | 0 | cancelled", output.getvalue())
        self.assertIn("getmac-tahoe | 60 | 840 | success", output.getvalue())
        self.assertIn("50 minutes", output.getvalue())
