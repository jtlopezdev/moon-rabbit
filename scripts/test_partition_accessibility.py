# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest

from partition_accessibility import estimate, plan


def enumeration(tests):
    return {
        "errors": [],
        "values": [{"enabledTests": [{"identifier": test} for test in tests], "disabledTests": []}],
    }


def identifiers(count):
    return [f"MoonRabbitUITests/NewSuite/testNew{index}()" for index in range(count)]


class AccessibilityGroups(unittest.TestCase):
    def test_new_tests_scale_at_the_time_boundary_and_are_never_dropped_at_the_cap(self):
        for count, runners in ((1, 1), (15, 1), (16, 2), (31, 3), (46, 4), (90, 4)):
            with self.subTest(count=count):
                tests = identifiers(count)
                groups = plan(enumeration(tests))
                self.assertEqual(len(groups), runners)
                self.assertTrue(all(groups))
                self.assertCountEqual(sum(groups, []), tests)
                self.assertEqual(groups, plan(enumeration(reversed(tests))))

    def test_long_cases_are_balanced_by_duration(self):
        tests = identifiers(12) + [
            "MoonRabbitUITests/TerminalAccessibilityAuditTests/testCancelClipboardRequestsWithEscapeAndReturn()",
            "MoonRabbitUITests/TerminalAccessibilityAuditTests/testEscapeFromReplacePreservesTheExistingExport()",
        ]
        left, right = plan(enumeration(tests))
        self.assertIn(tests[-2], left)
        self.assertIn(tests[-1], right)
        self.assertLessEqual(abs(sum(map(estimate, left)) - sum(map(estimate, right))), 12)

    def test_rejects_empty_duplicate_disabled_and_invalid_discovery(self):
        test = identifiers(1)[0]
        disabled = enumeration([test])
        disabled["values"][0]["disabledTests"] = [{"identifier": "skipped"}]
        for report in (enumeration([]), enumeration([test, test]), disabled, enumeration(["Other/Suite/test()"]),
                       enumeration([test + "\n"]), enumeration([test]) | {"errors": ["discovery failed"]}):
            with self.subTest(report=report), self.assertRaises(ValueError):
                plan(report)

    def test_matrix_selects_every_discovered_test_once_and_matches_local_run(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            tests = identifiers(32)
            (root / "tests.json").write_text(json.dumps(enumeration(tests)))
            script = Path(__file__).with_name("partition_accessibility.py")
            matrix = json.loads(subprocess.check_output([sys.executable, "-B", script, directory]))
            self.assertEqual(matrix, [1, 2, 3])
            report = json.loads((root / "plan.json").read_text())
            self.assertEqual(report["groups"], matrix)
            self.assertEqual(len(report["assignments"]), len(matrix))
            selected = []
            for group in matrix:
                selection = (root / f"group-{group}").read_text().splitlines()
                self.assertEqual(report["assignments"][group - 1], selection)
                selected.extend(selection)
            self.assertCountEqual(selected, tests)
            self.assertCountEqual(selected, (root / "all").read_text().splitlines())

    def test_worker_requires_the_entire_plan_before_selecting_a_group(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            tests = identifiers(16)
            script = Path(__file__).with_name("partition_accessibility.py")
            (root / "tests.json").write_text(json.dumps(enumeration(reversed(tests))))
            expected = root / "expected.json"
            groups = plan(enumeration(tests))
            for indices, assignments, accepted in (
                ([1, 2], groups, True),
                ([1], groups, False),
                ([1, 2], [groups[0], groups[1][:-1]], False),
                ([1, 2], groups[::-1], False),
            ):
                with self.subTest(indices=indices, assignments=assignments):
                    expected.write_text(json.dumps({"groups": indices, "assignments": assignments}) + "\n")
                    result = subprocess.run([sys.executable, "-B", script, root, expected],
                                            capture_output=True, text=True, timeout=5)
                    self.assertEqual(result.returncode == 0, accepted, result.stderr)
                    if not accepted:
                        self.assertIn("different accessibility test plan", result.stderr)
