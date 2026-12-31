# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

from contextlib import redirect_stderr, redirect_stdout
from io import StringIO
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from check_test_results import main, verify_batch
from xcode_fixture import passed_arguments, report


NATIVE_TEST = "MoonRabbitTests/TerminalWindowTests/nativeAction()"
POLICY_TEST = "MoonRabbitTests/PolicyTests/acceptsInput(mode:)"
SMOKE_TESTS = (
    "MoonRabbitTests/TerminalWindowTests/realCodexQuestionLifecycleInZsh()",
    "MoonRabbitTests/TerminalWindowTests/realCodexProjectWorkflowInLoginZsh()",
    "MoonRabbitTests/TerminalWindowTests/realClaudeQuestionLifecycleInZsh()",
    "MoonRabbitTests/TerminalWindowTests/realOpenCodeQuestionLifecycleInZsh()",
)


class TestResultChecks(unittest.TestCase):
    def test_a_passing_scenario_requires_each_argument_result(self):
        test = "MoonRabbitTests/TerminalWindowTests/finishedSessionRejectsRelaunch(_:ending:)"
        result = report((test, "Passed"))
        case = result["testNodes"][0]["children"][0]["children"][0]
        rows = passed_arguments(map(str, range(3)))
        case["children"] = rows
        self.assertEqual(verify_batch([test], result), [])
        for invalid in ([], rows[:2], rows[:2] + rows[:1], rows + rows[:1], rows[:2] + [dict(rows[2], result="Skipped")]):
            case["children"] = invalid
            with self.subTest(invalid=invalid):
                self.assertIn("3 distinct passing cases", verify_batch([test], result)[0])

    def check_result(self, test, outcome, *, allow_skips=False, **target):
        actual = report(**target) if outcome is None else report((test, outcome), **target)
        problem = outcome if outcome is not None else "missing from the test result"
        expected = [] if outcome == "Passed" else [f"{test}: {problem}"]
        options = {"allow_agent_smoke_skips": True} if allow_skips else {}
        self.assertEqual(verify_batch({test}, actual, **options), expected)

    def test_ui_audits_require_a_recorded_pass(self):
        test = "MoonRabbitUITests/TerminalAccessibilityAuditTests/testTerminalWindowBeforeAndAfterSplit()"
        target = {"bundle": "MoonRabbitUITests", "kind": "UI test bundle"}
        self.check_result(test, "Passed", **target)
        self.check_result(test, "Skipped", **target)
        self.check_result(test, None, **target)

    def test_only_agent_smokes_can_skip_and_only_when_debug_explicitly_allows_it(self):
        tests = (*SMOKE_TESTS, POLICY_TEST)
        actual = report(*((test, "Skipped") for test in tests))
        self.assertEqual(verify_batch(tests, actual, allow_agent_smoke_skips=True), [f"{POLICY_TEST}: Skipped"])
        for test in SMOKE_TESTS:
            with self.subTest(test=test):
                self.check_result(test, "Skipped")
                self.check_result(test, "Passed")
                self.check_result(test, None, allow_skips=True)
                self.check_result(test, "Failed", allow_skips=True)

    def test_successful_result_cannot_silently_omit_a_selected_test(self):
        actual = report((NATIVE_TEST, "Passed"))
        self.assertEqual(verify_batch({NATIVE_TEST, POLICY_TEST}, actual), [
            f"{POLICY_TEST}: missing from the test result",
        ])

    def test_an_ordinary_test_must_pass(self):
        for status in ("Skipped", "Failed"):
            with self.subTest(status=status):
                self.check_result(NATIVE_TEST, status)

    def test_unexpected_and_duplicate_results_fail_the_batch(self):
        actual = report((NATIVE_TEST, "Passed"), (NATIVE_TEST, "Passed"), (POLICY_TEST, "Passed"))
        self.assertEqual(verify_batch({NATIVE_TEST}, actual), [
            f"{NATIVE_TEST}: unexpected or duplicate test result",
            f"{POLICY_TEST}: unexpected or duplicate test result",
        ])

    def test_command_checks_the_selection_and_prints_only_recorded_durations(self):
        selected = f"{NATIVE_TEST}\n{POLICY_TEST}"
        cases = (
            (None, "fixture", "test-selection", ()),
            ("", "fixture", "No tests selected", ()),
            (NATIVE_TEST, None, "Missing or empty test record", ()),
            (NATIVE_TEST, "", "Missing or empty test record", ()),
            (selected, "fixture", None, ()),
            (selected, "fixture", None, ("--timings",)),
        )
        response = json.dumps(report(
            (NATIVE_TEST, "Passed"), (POLICY_TEST, "Passed"), durations={NATIVE_TEST: 1.2},
        ))
        for selection_text, info_text, error, flags in cases:
            with self.subTest(selection=selection_text, info=info_text, flags=flags), TemporaryDirectory() as temporary:
                selection = Path(temporary) / "test-selection"
                bundle = Path(temporary) / "Tests.xcresult"
                bundle.mkdir()
                if selection_text is not None:
                    selection.write_text(selection_text, encoding="utf-8")
                if info_text is not None:
                    (bundle / "Info.plist").write_text(info_text, encoding="utf-8")
                arguments = ["check_test_results.py", str(selection), str(bundle), *flags]
                with (
                    patch("sys.argv", arguments),
                    patch("check_test_results.subprocess.check_output", return_value=response) as xcresult,
                    redirect_stdout(StringIO()) as timings,
                    redirect_stderr(StringIO()) as diagnostics,
                ):
                    self.assertEqual(main(), int(error is not None))
                if error is None:
                    xcresult.assert_called_once()
                    self.assertEqual(diagnostics.getvalue(), "")
                    self.assertEqual(timings.getvalue().split(), ["1.2s", NATIVE_TEST] if flags else [])
                else:
                    xcresult.assert_not_called()
                    self.assertEqual(timings.getvalue(), "")
                    self.assertIn(error, diagnostics.getvalue())
