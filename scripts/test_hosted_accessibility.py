# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from hosted_accessibility import HIDDEN_WINDOW_TESTS, require_agent, run_batches, selected_tests


def plan(names):
    return {"errors": [], "values": [{"enabledTests": [{"identifier": name} for name in names]}]}


class HostedSelectionTests(unittest.TestCase):
    hosted = "MoonRabbitTests/TerminalHostedAccessibilityTests/localKeys()"
    windows = ["MoonRabbitTests/TerminalWindowTests/" + name for name in HIDDEN_WINDOW_TESTS]

    def test_rejects_ordinary_debug_builds_before_discovery(self):
        agent = {"CFBundleIdentifier": "local.test.agent", "LSUIElement": True}
        require_agent(agent, "local.test.agent")
        with self.assertRaises(ValueError):
            require_agent(agent, "local.test.other")
        for flag in (None, False, "NO"):
            with self.subTest(flag=flag), self.assertRaises(ValueError):
                require_agent(dict(agent, LSUIElement=flag), "local.test.agent")

    def test_excludes_sibling_suites_and_unreviewed_window_tests(self):
        others = [
            "MoonRabbitTests/TerminalWindowTests/opensWindow()",
            "MoonRabbitTests/TerminalHostedAccessibilityTestsExtra/opensWindow()",
            "MoonRabbitUITests/TerminalHostedAccessibilityTests/localKeys()",
        ]
        selected = selected_tests(plan([self.hosted, *others, *self.windows]))
        self.assertCountEqual(selected, [self.hosted, *self.windows])
        self.assertEqual(len(selected), len(set(selected)))

    def test_requires_both_the_suite_and_each_named_method(self):
        with self.assertRaises(ValueError):
            selected_tests(plan(self.windows))
        with self.assertRaises(ValueError):
            selected_tests(plan([self.hosted, *self.windows[1:]]))

    def test_discovers_parameters_but_executes_only_the_reviewed_methods(self):
        executed = []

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
                listing.write_text(json.dumps(plan([self.hosted, other, *self.windows])))
            else:
                self.assertTrue(filters)
                executed.extend(filters)

        with TemporaryDirectory() as scratch, patch("hosted_accessibility.subprocess.run", xcode):
            count = run_batches(["xcodebuild"], Path(scratch))
        self.assertEqual(count, 1 + len(self.windows))
        self.assertCountEqual(executed, [self.hosted, *self.windows])
