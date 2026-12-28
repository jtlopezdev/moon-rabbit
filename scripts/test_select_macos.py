# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

"""Exercise capacity selection without network access or a live runner."""

from datetime import datetime, timedelta, timezone
import unittest
from unittest.mock import patch

import select_macos as routing


NOW = datetime(2026, 12, 28, tzinfo=timezone.utc)


def ago(seconds):
    return (NOW - timedelta(seconds=seconds)).isoformat()


QUEUED = dict(labels=["macos-26"], runner_id=0, conclusion=None, created_at=ago(300),
              started_at=ago(300), completed_at=None)
GATE = dict(name="quality", status="completed", labels=["ubuntu-slim"])
MAC = dict(name="Debug", labels=["getmac-tahoe"], runner_id=123, started_at=ago(61), completed_at=ago(0))


class CapacityTests(unittest.TestCase):
    def test_queue_boundaries_and_abandoned_jobs(self):
        for changes, expected in (
            ({}, True), (dict(created_at=ago(299)), False),
            (dict(conclusion="cancelled", completed_at=ago(0)), True),
            (dict(conclusion="cancelled", completed_at=ago(1)), False),
            (dict(conclusion="skipped"), False), (dict(labels=["ubuntu-slim"]), False),
            (dict(labels=["getmac-tahoe"]), False),
            (dict(runner_id=1, started_at=ago(1)), False),
            (dict(runner_id=1, started_at=ago(0)), True),
            (dict(runner_id=1, started_at=ago(7201), created_at=ago(8000)), False),
        ):
            with self.subTest(changes=changes):
                self.assertEqual(routing.congested(QUEUED | changes, NOW), expected)

    def test_incomplete_work_reserves_all_jobs_and_completed_work_rounds_each_mac_up(self):
        self.assertEqual(routing.minutes([MAC]), routing.RESERVE)
        self.assertEqual(routing.minutes([GATE, MAC, MAC | dict(labels=["getmac-sequoia"]), QUEUED]), 6)
        self.assertEqual(routing.minutes([GATE, MAC | dict(runner_id=0)]), 0)
        self.assertEqual(routing.minutes([GATE, MAC | dict(labels=["getmac-tahoe-rc"])]), 3)

    def test_admission_requires_congestion_and_complete_history_with_room_for_the_whole_run(self):
        marker = dict(created_at=ago(1), workflow_run=dict(id=1))
        history = dict(total_count=1, artifacts=[marker])
        response = {
            "workflows/quality.yml/runs?per_page=8": dict(workflow_runs=[dict(id=3), dict(id=2)]),
            "runs/2/jobs?per_page=100": dict(jobs=[QUEUED]),
            "artifacts?name=quality-getmac&per_page=100": history,
            "runs/1/attempts/1/jobs?per_page=100": dict(total_count=2, jobs=[GATE, MAC]),
        }

        def choose(**changes):
            return routing.choose((response | changes).__getitem__, 3, NOW)

        with patch.object(routing, "LIMIT", routing.RESERVE + 3):
            self.assertTrue(choose())
            self.assertFalse(choose(**{"runs/2/jobs?per_page=100": dict(jobs=[])}))
            self.assertFalse(choose(**{"artifacts?name=quality-getmac&per_page=100": history | dict(total_count=2)}))
            self.assertFalse(choose(**{"runs/1/attempts/1/jobs?per_page=100": dict(total_count=3, jobs=[])}))
        with patch.object(routing, "LIMIT", routing.RESERVE + 2):
            self.assertFalse(choose())
            marker["created_at"] = ago(31 * 86400 + 1)
            self.assertTrue(choose())
