# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import json
import os
from pathlib import Path
import plistlib
from unittest.mock import patch
from uuid import NAMESPACE_URL, uuid5

import hosted_accessibility as hosted
from optimized_tests import Method
from partition_tests import SCENARIO_ROWS
from script_fixture import ScriptCase, fixture
from xcode_fixture import debug_host, enumeration, passed_arguments, report


def hosted_report(tests):
    def arguments(name):
        return hosted.EXPORT_CASES.get(name, range(SCENARIO_ROWS.get(name, 0)))

    return report(*((name, "Passed") for name in tests), arguments=arguments, nested=False)


class HostedResultTests(ScriptCase):
    def test_a_passing_method_cannot_mask_a_missing_skipped_or_duplicate_ordering(self):
        test = f"{hosted.HOSTED_SUITE}/hostedExportWritesHistoryWithUnmodifiedCompletions(sameFile:)"
        result = hosted_report([test])
        node = result["testNodes"][0]["children"][0]
        for cases in ([], ["false"], ["false", "false"], ["false", "other"]):
            node["children"] = passed_arguments(cases)
            with self.subTest(cases=cases), self.assertRaisesRegex(ValueError, "sameFile"):
                hosted.verify_results([test], result)
        node["children"] = passed_arguments(["true", "false"])
        hosted.verify_results([test], result)
        node["children"][0]["result"] = "Skipped"
        with self.assertRaisesRegex(ValueError, "Skipped"):
            hosted.verify_results([test], result)


class HostedLaunchTests(ScriptCase):
    def setUp(self):
        self.directory = self.temporary()
        identifier = "local.moonrabbit.hosted-" + uuid5(NAMESPACE_URL, Path.cwd().as_uri()).hex
        products = self.directory / "Build/Products"
        info = plistlib.dumps({"CFBundleIdentifier": identifier, "LSBackgroundOnly": True})
        self.info = fixture(products / "Debug/Moon Rabbit.app/Contents/Info.plist", info)
        self.spec = products / "MoonRabbit_test.xctestrun"
        self.target = debug_host(identifier)
        self.build = self.start_patch(patch("hosted_accessibility.subprocess.run"))
        self.discover = self.start_patch(patch.object(hosted, "run_batches"))

    def reject_before_discovery(self, error=None):
        with self.assertRaises(ValueError) as failure:
            hosted.run(self.directory, derived=self.directory)
        if error:
            self.assertRegex(str(failure.exception), error)
        self.discover.assert_not_called()

    def test_rejects_an_agent_that_can_activate_before_discovery(self):
        self.spec.write_bytes(plistlib.dumps({"MoonRabbitTests": self.target}))
        info = {"CFBundleIdentifier": self.target["TestHostBundleIdentifier"], "LSUIElement": True}
        self.info.write_bytes(plistlib.dumps(info))
        self.reject_before_discovery("background-only")
        self.assertIn("INFOPLIST_KEY_LSBackgroundOnly=YES", self.build.call_args.args[0])

    def test_refuses_ordinary_startup_or_another_host_before_discovery(self):
        for change in (
            {"EnvironmentVariables": {}},
            {"EnvironmentVariables": {"MOON_RABBIT_TEST_HOST": "0"}},
            {"EnvironmentVariables": {"MOON_RABBIT_TEST_HOST": 1}},
            {"TestHostBundleIdentifier": "local.moonrabbit.debug"},
            {"TestHostPath": "__TESTROOT__/Release/Moon Rabbit.app"},
            {"TestBundlePath": "__TESTHOST__/Other.xctest"},
        ):
            self.spec.write_bytes(plistlib.dumps({"MoonRabbitTests": dict(self.target, **change)}))
            with self.subTest(change=change):
                self.reject_before_discovery()

    def test_only_one_isolated_test_target_can_be_discovered(self):
        self.reject_before_discovery()
        self.spec.write_bytes(plistlib.dumps({"MoonRabbitTests": self.target, "Other": {}}))
        self.reject_before_discovery()
        self.spec.write_bytes(plistlib.dumps({"MoonRabbitTests": self.target}))
        with patch.dict(os.environ, TEST_RUNNER_MOON_RABBIT_TEST_HOST="0"):
            self.reject_before_discovery()
        with patch.dict(os.environ, TEST_RUNNER_MOON_RABBIT_TEST_HOST="1"):
            hosted.run(self.directory, derived=self.directory)
        self.discover.assert_called_once()


class HostedSelectionTests(ScriptCase):
    local_test = "MoonRabbitTests/TerminalHostedAccessibilityTests/localKeys()"
    windows = ["MoonRabbitTests/TerminalWindowTests/" + name for name in hosted.HIDDEN_WINDOW_TESTS]
    families = [name for name in SCENARIO_ROWS if name.startswith(hosted.HOSTED_SUITE + "/")]
    expected = [local_test, *hosted.EXPORT_CASES, *families, *windows, *hosted.COMMAND_METHODS]

    def test_rejects_ordinary_debug_builds_before_discovery(self):
        agent = {"CFBundleIdentifier": "local.test.agent", "LSBackgroundOnly": True}
        hosted.require_agent(agent, "local.test.agent")
        with self.assertRaises(ValueError):
            hosted.require_agent(agent, "local.test.other")
        for flag in (None, False, "NO"):
            with self.subTest(flag=flag), self.assertRaises(ValueError):
                hosted.require_agent(dict(agent, LSBackgroundOnly=flag), "local.test.agent")

    def test_excludes_sibling_suites_and_unreviewed_window_tests(self):
        others = [
            "MoonRabbitTests/TerminalWindowTests/opensWindow()",
            "MoonRabbitTests/TerminalCompletedCommandTests/unreviewed()",
            "MoonRabbitTests/TerminalHostedAccessibilityTestsExtra/opensWindow()",
            "MoonRabbitUITests/TerminalHostedAccessibilityTests/localKeys()",
        ]
        selected = hosted.selected_tests(enumeration([*self.expected, *others]))
        self.assertCountEqual(selected, self.expected)
        self.assertEqual(len(selected), len(set(selected)))

    def test_detached_menu_selection_leaves_installed_menus_and_sheets_out(self):
        prefix = "MoonRabbitTests/TerminalWindowTests/"
        desktop = [
            prefix + "secureKeyboardEntryIsOffByDefaultInTheNativeApplicationMenu()",
            prefix + "unrelatedNativeSheetSuspendsSecureKeyboardEntryUntilItCloses()",
            prefix + "optionMetaRequiresUnobstructedTerminalFocus(sheet:)",
            prefix + "prismSharedInsertionRefusesSheetAndClosedSession()",
            prefix + "keepSelectionValidatesWithoutExtractingText()",
        ]
        selected = hosted.selected_tests(enumeration([*self.expected, *desktop]))
        self.assertIn(prefix + "optionMetaMenuWorksWithAnInjectedTerminalSession()", selected)
        self.assertIn(prefix + "secureKeyboardSuspendsAndRechecksFocus(background:)", selected)
        self.assertTrue(set(desktop).isdisjoint(selected))

    def test_only_reviewed_release_window_methods_can_enter_the_hidden_host(self):
        self.assertIn("prismShellChecksReplies(backTab:status:expected:)", hosted.HIDDEN_WINDOW_TESTS)
        self.assertNotIn("measureOnePassageWithoutCopyingTheViewport()", hosted.HIDDEN_WINDOW_TESTS)
        with self.assertRaises(ValueError):
            Method("open()", "OtherTests", hidden=True)
        with self.assertRaises(ValueError):
            Method("open()", hidden="false")
        for rows in (0, -1, False, "2"):
            with self.subTest(rows=rows), self.assertRaises(ValueError):
                Method("open()", rows=rows)

    def test_requires_both_the_suite_and_each_named_method(self):
        with self.assertRaises(ValueError):
            hosted.selected_tests(enumeration(self.windows))
        with self.assertRaises(ValueError):
            hosted.selected_tests(enumeration(self.expected[:-1]))

    def test_requires_each_optimized_command_replay(self):
        self.assertIn("MoonRabbitTests/TerminalCompletedCommandTests/anAbortedInputCannotAcquireACompletion()",
                      hosted.COMMAND_METHODS)
        for missing in hosted.COMMAND_METHODS:
            with self.subTest(missing=missing), self.assertRaisesRegex(ValueError, "Missing hidden tests"):
                hosted.selected_tests(enumeration([test for test in self.expected if test != missing]))

    def test_duplicate_reviewed_methods_cannot_run_twice(self):
        with patch.object(hosted, "WINDOW_METHODS", [*self.windows, self.windows[0]]):
            with self.assertRaisesRegex(ValueError, "duplicate"):
                hosted.selected_tests(enumeration(self.expected))

    def test_a_partial_hosted_suite_cannot_silently_omit_export_tests(self):
        for missing in hosted.EXPORT_CASES:
            with self.subTest(missing=missing), self.assertRaises(ValueError):
                hosted.selected_tests(enumeration([name for name in self.expected if name != missing]))

    def test_discovery_requires_registered_hosted_families(self):
        self.assertIn(f"{hosted.HOSTED_SUITE}/pickerSelectionTracksPaneIdentity(change:)", self.families)
        for missing in self.families:
            with self.subTest(missing=missing), self.assertRaises(ValueError):
                hosted.selected_tests(enumeration([name for name in self.expected if name != missing]))

    def test_an_invalid_batch_plan_never_executes_an_unfiltered_host(self):
        directory = self.temporary()
        (directory / "tests.json").write_text(json.dumps(enumeration(self.expected)))
        for batches in ([], [[]], [[], self.expected], [self.windows]):
            with self.subTest(batches=batches), patch.object(hosted, "host_batches", return_value=batches):
                with patch.object(hosted.subprocess, "run") as launch:
                    with self.assertRaisesRegex(ValueError, "batch"):
                        hosted.run_batches(["xcodebuild"], directory)
                    self.assertEqual(launch.call_count, 1)
                    self.assertIn("-enumerate-tests", launch.call_args.args[0])

    def test_discovers_parameters_but_executes_only_the_reviewed_methods(self):
        executed = []
        reports = {}

        def xcode(command, check):
            self.assertTrue(check)
            if command[0] != "xcodebuild" or "test-without-building" not in command:
                return
            filters = [
                v.removeprefix("-only-testing:") for v in command
                if str(v).startswith("-only-testing:")
            ]
            if "-enumerate-tests" in command:
                self.assertFalse(filters)
                listing = command[command.index("-test-enumeration-output-path") + 1]
                other = "MoonRabbitTests/TerminalWindowTests/opensWindow()"
                listing.write_text(json.dumps(enumeration([other, *self.expected])))
            else:
                self.assertTrue(filters)
                executed.extend(filters)
                result = command[command.index("-resultBundlePath") + 1]
                self.assertNotIn(result, reports)
                reports[result] = hosted_report(filters)

        self.start_patch(patch("hosted_accessibility.subprocess.run", xcode))
        read = self.start_patch(patch.object(hosted, "read_report", side_effect=reports.__getitem__))
        count = hosted.run_batches(["xcodebuild"], self.temporary())
        self.assertGreater(len(reports), 1)
        self.assertEqual(read.call_count, len(reports))
        self.assertEqual(count, len(self.expected))
        self.assertCountEqual(executed, self.expected)
