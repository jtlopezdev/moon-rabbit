# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

from contextlib import redirect_stderr
from io import StringIO
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from check_test_results import main, verify_batch


NATIVE_TEST = "MoonRabbitTests/TerminalWindowTests/nativeAction()"
POLICY_TEST = "MoonRabbitTests/PolicyTests/acceptsInput(mode:)"
SMOKE_TESTS = (
    "MoonRabbitTests/TerminalWindowTests/realCodexQuestionLifecycleInZsh()",
    "MoonRabbitTests/TerminalWindowTests/realCodexProjectWorkflowInLoginZsh()",
    "MoonRabbitTests/TerminalWindowTests/realClaudeQuestionLifecycleInZsh()",
    "MoonRabbitTests/TerminalWindowTests/realOpenCodeQuestionLifecycleInZsh()",
)


def report(*outcomes, bundle="MoonRabbitTests", kind="Unit test bundle"):
    cases = [
        {"nodeType": "Test Case", "nodeIdentifier": identifier.split("/", 1)[1], "result": outcome}
        for identifier, outcome in outcomes
    ]
    return {"testNodes": [{"nodeType": kind, "name": bundle, "children": [
        {"nodeType": "Test Suite", "children": cases},
    ]}]}


class TestResultChecks(unittest.TestCase):
    def test_ui_audits_require_a_recorded_pass(self):
        test = "MoonRabbitUITests/TerminalAccessibilityAuditTests/testTerminalWindowBeforeAndAfterSplit()"
        target = {"bundle": "MoonRabbitUITests", "kind": "UI test bundle"}
        self.assertEqual(verify_batch({test}, report((test, "Passed"), **target)), [])
        self.assertEqual(
            verify_batch({test}, report((test, "Skipped"), **target)), [f"{test}: Skipped"],
        )
        self.assertEqual(
            verify_batch({test}, report(**target)), [f"{test}: missing from the test result"],
        )

    def test_allows_only_the_dedicated_agent_smokes_to_skip_in_the_debug_batches(self):
        tests = (*SMOKE_TESTS, POLICY_TEST)
        actual = report(*((test, "Skipped") for test in tests))
        self.assertEqual(
            verify_batch(tests, actual, allow_agent_smoke_skips=True),
            [f"{POLICY_TEST}: Skipped"],
        )

    def test_dedicated_agent_smokes_require_a_recorded_pass(self):
        for test in SMOKE_TESTS:
            with self.subTest(test=test):
                self.assertEqual(verify_batch({test}, report((test, "Skipped"))), [f"{test}: Skipped"])
                self.assertEqual(verify_batch({test}, report((test, "Passed"))), [])

    def test_debug_batches_reject_missing_or_failed_agent_smokes(self):
        for test in SMOKE_TESTS:
            with self.subTest(test=test):
                self.assertEqual(
                    verify_batch({test}, report(), allow_agent_smoke_skips=True),
                    [f"{test}: missing from the test result"],
                )
                self.assertEqual(
                    verify_batch({test}, report((test, "Failed")), allow_agent_smoke_skips=True),
                    [f"{test}: Failed"],
                )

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

    def test_command_requires_a_nonempty_selection_and_result_record(self):
        cases = (
            (None, "fixture", "test-selection"),
            ("", "fixture", "No tests selected"),
            (NATIVE_TEST, None, "Missing or empty test record"),
            (NATIVE_TEST, "", "Missing or empty test record"),
            (NATIVE_TEST, "fixture", None),
        )
        response = json.dumps(report((NATIVE_TEST, "Passed")))
        for selection_text, info_text, error in cases:
            with self.subTest(selection=selection_text, info=info_text), TemporaryDirectory() as temporary:
                selection = Path(temporary) / "test-selection"
                bundle = Path(temporary) / "Tests.xcresult"
                bundle.mkdir()
                if selection_text is not None:
                    selection.write_text(selection_text, encoding="utf-8")
                if info_text is not None:
                    (bundle / "Info.plist").write_text(info_text, encoding="utf-8")
                arguments = ["check_test_results.py", str(selection), str(bundle)]
                diagnostics = StringIO()
                with (
                    patch("sys.argv", arguments),
                    patch("check_test_results.subprocess.check_output", return_value=response) as xcresult,
                    redirect_stderr(diagnostics),
                ):
                    self.assertEqual(main(), int(error is not None))
                if error is None:
                    xcresult.assert_called_once()
                    self.assertEqual(diagnostics.getvalue(), "")
                else:
                    xcresult.assert_not_called()
                    self.assertIn(error, diagnostics.getvalue())
