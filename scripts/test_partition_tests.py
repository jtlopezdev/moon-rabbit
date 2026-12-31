# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from optimized_tests import Method
from partition_tests import SCENARIO_ROWS, TESTS_PER_HOST, partition_tests, scenario_rows, selected_tests
from xcode_fixture import enumeration


class TestBatches(unittest.TestCase):
    def assert_batches(self, identifiers, expected):
        self.assertEqual(partition_tests(enumeration(identifiers)), expected)
        text = "\n".join(identifiers)
        self.assertEqual(selected_tests(text), expected)
        self.assertEqual(selected_tests(text + "\n"), expected)

    def test_overlapping_selections_cannot_overwrite_a_family_count(self):
        with self.assertRaisesRegex(ValueError, "Duplicate test registration"):
            scenario_rows([Method("first(_:)", hidden=True), Method("first(_:)", rows=2)])

    def test_release_inventory_and_batches_agree(self):
        with TemporaryDirectory() as scratch:
            selection = Path(scratch) / "selection"
            batches = Path(scratch) / "batches"
            script = Path(__file__).with_name("partition_tests.py")
            subprocess.run([sys.executable, "-B", script, "--optimized", selection, batches], check=True, timeout=10)
            names = selection.read_text()
            self.assertIn("MoonRabbitTests/TerminalWindowTests/measureOnePassageWithoutCopyingTheViewport()", names)
            self.assertIn("MoonRabbitTests/PrismFindRegexTests/cancelledSearchCannotAdvance(_:regex:lines:)", names)
            self.assertEqual([p.read_text().splitlines() for p in sorted(batches.iterdir())], selected_tests(names))

    def test_every_discovered_test_runs_once_in_order(self):
        identifiers = [
            f"MoonRabbitTests/PolicyTests/test{index}()"
            for index in range(2 * TESTS_PER_HOST + 1)
        ]
        self.assert_batches(
            identifiers,
            [identifiers[:TESTS_PER_HOST], identifiers[TESTS_PER_HOST:-1], identifiers[-1:]],
        )

    def test_single_and_parameterized_window_methods_share_the_appkit_budget(self):
        # Two observed stalls involved 40 and 34 methods, respectively.
        half = TESTS_PER_HOST // 2
        for total, repeated in (
            (40, 8), (34, 14), (TESTS_PER_HOST + 1, TESTS_PER_HOST + 1),
            (2 * TESTS_PER_HOST, 2 * TESTS_PER_HOST),
        ):
            identifiers = [
                f"MoonRabbitTests/TerminalWindowTests/test{index}({'value:' if index < repeated else ''})"
                for index in range(total)
            ]
            with self.subTest(total=total):
                expected = [identifiers[start:start + half] for start in range(0, total, half)]
                self.assert_batches(identifiers, expected)

    def test_window_matrix_moves_intact_when_only_one_slot_remains(self):
        policy = [f"MoonRabbitTests/PolicyTests/test{index}(value:)" for index in range(TESTS_PER_HOST - 1)]
        windows = [
            "MoonRabbitTests/TerminalWindowTests/delayedInputRequiresTheOriginalRecipient(_:replacing:)",
            "MoonRabbitTests/TerminalWindowTests/next()",
        ]
        self.assert_batches(policy + windows, [policy, windows])

    def test_a_family_must_fit_in_one_host_including_window_overhead(self):
        for suite, overhead in (("TerminalWindowTests", 1), ("TerminalHostedAccessibilityTests", 0)):
            family = f"MoonRabbitTests/{suite}/matrix(_:)"
            limit = TESTS_PER_HOST - overhead
            with self.subTest(suite=suite), patch.dict(SCENARIO_ROWS, {family: limit}):
                self.assert_batches([family], [[family]])
                SCENARIO_ROWS[family] += 1
                with self.assertRaisesRegex(ValueError, "matrix"):
                    selected_tests(family)

    def test_multi_argument_window_matrix_needs_room_for_all_its_fixtures(self):
        prefix = [f"MoonRabbitTests/PolicyTests/test{index}(a:b:)" for index in range(TESTS_PER_HOST - 10)]
        matrix = "MoonRabbitTests/TerminalWindowTests/closingAReplacedLoginShellRequiresConsent(_:reportsWorking:)"
        single = "MoonRabbitTests/TerminalWindowTests/next()"
        self.assert_batches(prefix + [matrix, single], [prefix + [matrix], [single]])
        self.assert_batches(prefix + [single, matrix], [prefix + [single], [matrix]])

    def test_a_single_argument_can_launch_many_window_fixtures(self):
        prefix = [f"MoonRabbitTests/PolicyTests/test{i}()" for i in range(TESTS_PER_HOST - 7)]
        family = "MoonRabbitTests/TerminalWindowTests/linkConfirmationFollowsSessionLifetime(answer:)"
        single = "MoonRabbitTests/TerminalWindowTests/next()"
        self.assert_batches(prefix + [family, single], [prefix + [family], [single]])
        self.assert_batches(prefix + [single, family], [prefix + [single], [family]])

    def test_discovery_cannot_silently_drop_a_whole_family(self):
        plan = enumeration(["MoonRabbitTests/Suite/other()"])
        with self.assertRaisesRegex(ValueError, "missingCase"):
            partition_tests(plan, required=["MoonRabbitTests/Suite/missingCase(_:)"])

    def test_an_empty_or_duplicated_enumeration_fails(self):
        for identifiers in ([], ["test()", "test()"]):
            with self.subTest(identifiers=identifiers), self.assertRaises(ValueError):
                partition_tests(enumeration(identifiers))
        for text in ("", "test()\n\ntest2()", "test()\ntest()"):
            with self.subTest(text=text), self.assertRaises(ValueError):
                selected_tests(text)
