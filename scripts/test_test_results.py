# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import unittest

from check_test_results import CODEX_SMOKE_TEST, verify_batch


NATIVE_TEST = "MoonRabbitTests/TerminalWindowTests/nativeAction()"
POLICY_TEST = "MoonRabbitTests/PolicyTests/acceptsInput(mode:)"


def report(*outcomes):
    cases = [
        {"nodeType": "Test Case", "nodeIdentifier": identifier.split("/", 1)[1], "result": outcome}
        for identifier, outcome in outcomes
    ]
    return {"testNodes": [{"nodeType": "Unit test bundle", "name": "MoonRabbitTests", "children": [
        {"nodeType": "Test Suite", "children": cases},
    ]}]}


class TestResultChecks(unittest.TestCase):
    def test_matches_selected_tests_and_allows_the_separate_codex_smoke_test(self):
        actual = report((POLICY_TEST, "Passed"), (CODEX_SMOKE_TEST, "Skipped"))
        self.assertEqual(verify_batch({CODEX_SMOKE_TEST, POLICY_TEST}, actual, allow_codex_skip=True), [])

    def test_dedicated_codex_run_requires_a_recorded_pass(self):
        self.assertEqual(verify_batch({CODEX_SMOKE_TEST}, report((CODEX_SMOKE_TEST, "Skipped"))), [
            f"{CODEX_SMOKE_TEST}: Skipped",
        ])

    def test_successful_result_cannot_silently_omit_a_selected_test(self):
        actual = report((NATIVE_TEST, "Passed"))
        self.assertEqual(verify_batch({NATIVE_TEST, POLICY_TEST}, actual), [
            f"{POLICY_TEST}: missing from the test result",
        ])

    def test_an_ordinary_test_must_pass(self):
        for status in ("Skipped", "Failed"):
            with self.subTest(status=status):
                self.assertEqual(verify_batch({NATIVE_TEST}, report((NATIVE_TEST, status))), [
                    f"{NATIVE_TEST}: {status}",
                ])

    def test_unexpected_and_duplicate_results_fail_the_batch(self):
        actual = report((NATIVE_TEST, "Passed"), (NATIVE_TEST, "Passed"), (POLICY_TEST, "Passed"))
        self.assertEqual(verify_batch({NATIVE_TEST}, actual), [
            f"{NATIVE_TEST}: unexpected or duplicate test result",
            f"{POLICY_TEST}: unexpected or duplicate test result",
        ])
