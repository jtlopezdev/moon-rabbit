# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest

from check_coverage import APP_PRODUCT, LineCounts, evaluate


WINDOW = Path("Sources/Window.swift")
POLICY = Path("Sources/Policy/Launch.swift")
COVERAGE_CHECK = Path(__file__).resolve().with_name("check_coverage.py")


def entry(path, covered, executable):
    return {
        "path": str(path),
        "coveredLines": covered,
        "executableLines": executable,
    }


def report(*files):
    return json.dumps({"targets": [{"name": APP_PRODUCT, "files": files}]})


class CoverageTests(unittest.TestCase):
    def test_exact_thresholds_pass(self):
        data = {WINDOW: LineCounts(90, 100), POLICY: LineCounts(100, 100)}
        self.assertEqual(evaluate(data, {WINDOW, POLICY}), (LineCounts(190, 200), []))

    def test_overall_threshold_uses_unrounded_counts(self):
        # 94.999% displays as 95.00% in the report.
        _, issues = evaluate({WINDOW: LineCounts(94_999, 100_000)}, {WINDOW})
        self.assertTrue(any("requires 95%" in issue for issue in issues), issues)

    def test_source_and_policy_thresholds_are_independent(self):
        data = {WINDOW: LineCounts(89, 100), POLICY: LineCounts(999, 1000)}
        _, issues = evaluate(data, {WINDOW, POLICY})
        self.assertEqual(len(issues), 2)
        self.assertTrue(any("requires 90%" in issue for issue in issues))
        self.assertTrue(any("requires 100%" in issue for issue in issues))

    def test_missing_file_cannot_disappear_from_denominator_silently(self):
        _, issues = evaluate({WINDOW: LineCounts(100, 100)}, {WINDOW, POLICY})
        self.assertEqual(issues, [f"{POLICY}: missing from coverage"])

    def test_file_with_no_lines_does_not_fail_if_total_has_lines(self):
        data = {WINDOW: LineCounts(1, 1), POLICY: LineCounts(0, 0)}
        self.assertEqual(evaluate(data, {WINDOW, POLICY}), (LineCounts(1, 1), []))

    def test_zero_executable_lines_fail(self):
        _, issues = evaluate({WINDOW: LineCounts(0, 0)}, {WINDOW})
        self.assertIn("No executable lines", issues[0])


class CoverageCommandTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory(dir="/tmp")
        self.addCleanup(directory.cleanup)
        self.logical = Path(directory.name) / "checkout"
        self.root = self.logical.resolve()
        self.script = self.root / "scripts" / COVERAGE_CHECK.name
        self.script.parent.mkdir(parents=True)
        shutil.copyfile(COVERAGE_CHECK, self.script)

        # Exercise /tmp and /private/tmp on macOS, and an alias on other hosts too.
        self.alias = Path(directory.name) / "alias"
        self.alias.symlink_to(self.root, target_is_directory=True)
        test_file = Path("Tests/WindowTests.swift")
        for path in (WINDOW, POLICY, test_file):
            (self.root / path).parent.mkdir(exist_ok=True, parents=True)
            (self.root / path).touch()

        self.files = self.root / "swift-files"
        listed = (WINDOW, POLICY, test_file, Path("Sources/Deleted.swift"))
        self.files.write_bytes(("\0".join(map(str, listed)) + "\0").encode())
        self.policy = entry(self.root / POLICY, 100, 100)

    def check(self, contents):
        coverage = self.root / "coverage.json"
        coverage.write_text(contents, encoding="utf-8")
        return subprocess.run(
            [sys.executable, "-B", self.script, coverage, self.files], cwd=self.script.parent,
            capture_output=True, text=True, timeout=10,
        )

    def assert_missing_window(self, path):
        result = self.check(report(entry(path, 100, 100), self.policy))
        self.assertEqual(result.returncode, 1)
        self.assertEqual(result.stderr, f"error: {WINDOW}: missing from coverage\n")

    def test_equivalent_checkout_paths_preserve_totals_and_exclude_dependencies(self):
        dependency = self.root / ".build" / "SwiftTerm.swift"
        dependency.parent.mkdir()
        dependency.touch()
        unlisted = self.root / "Sources" / "Unlisted.swift"
        unlisted.touch()
        roots = ((self.root, self.root), (self.logical, self.logical),
                 (self.alias, self.alias), (self.root, self.alias))
        for window, policy in roots:
            with self.subTest(window=window, policy=policy):
                data = report(entry(window / WINDOW, 90, 100),
                              entry(policy / POLICY, 100, 100),
                              entry(dependency, 0, 1000), entry(unlisted, 0, 1000))
                result = self.check(data)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout,
                                 "First-party line coverage passed at 95.00% (190/200 lines).\n")
                self.assertEqual(result.stderr, "")

    def test_unlisted_pipe_cannot_block_coverage(self):
        pipe = self.root / "pipe"
        os.mkfifo(pipe)
        data = report(entry(self.root / WINDOW, 100, 100), self.policy, entry(pipe, 0, 100))
        result = self.check(data)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_policy_and_overall_failures_match_through_an_alias(self):
        for root in (self.root, self.alias):
            with self.subTest(root=root):
                data = report(entry(root / WINDOW, 90, 100), entry(root / POLICY, 99, 100))
                result = self.check(data)
                self.assertEqual(result.returncode, 1)
                self.assertEqual(result.stderr, (
                    f"error: {POLICY}: 99.00% (99/100 lines), requires 100%\n"
                    "error: Overall: 94.50% (189/200 lines), requires 95%\n"
                ))

    def test_duplicates_fail_in_either_order(self):
        physical = entry(self.root / WINDOW, 100, 100)
        alias = entry(self.alias / WINDOW, 0, 100)
        for pair in ((physical, physical), (physical, alias), (alias, physical)):
            with self.subTest(pair=pair):
                result = self.check(report(*pair, self.policy))
                self.assertEqual(result.returncode, 1)
                self.assertIn(f"Duplicate coverage entry: {WINDOW}", result.stderr)

    def test_case_aliases_follow_the_filesystem(self):
        source = self.root / WINDOW
        alternate = self.root.with_name("CHECKOUT") / "sources" / "window.swift"
        if not alternate.exists():
            alternate.parent.mkdir(parents=True, exist_ok=True)
            alternate.touch()
            self.assert_missing_window(alternate)
            return
        self.assertTrue(alternate.samefile(source))
        physical = entry(source, 100, 100)
        alias = entry(alternate, 100, 100)
        result = self.check(report(alias, self.policy))
        self.assertEqual(result.returncode, 0, result.stderr)
        result = self.check(report(physical, alias, self.policy))
        self.assertEqual(result.returncode, 1)
        self.assertIn(f"Duplicate coverage entry: {WINDOW}", result.stderr)

    def test_an_outside_hard_link_does_not_count_as_the_listed_source(self):
        other = self.root.with_name("other.swift")
        other.hardlink_to(self.root / WINDOW)
        self.assert_missing_window(other)

    def test_symlink_loop_fails_as_invalid_input(self):
        loop = self.root / "loop"
        loop.symlink_to(loop)
        result = self.check(report(entry(loop, 100, 100), self.policy))
        self.assertEqual(result.returncode, 1)
        self.assertTrue(result.stderr.startswith("error: invalid coverage input:"), result.stderr)

    def test_invalid_counts_fail(self):
        for covered, executable in [(2, 1), (-1, 1), (True, 1), (0, "1")]:
            with self.subTest(covered=covered, executable=executable):
                source = entry(self.alias / WINDOW, covered, executable)
                result = self.check(report(source, self.policy))
                self.assertEqual(result.returncode, 1)
                self.assertIn("invalid coverage input", result.stderr)

    def test_unrelated_paths_cannot_stand_in_for_a_source(self):
        outside = self.root.with_name("checkout-copy") / WINDOW
        outside.parent.mkdir(parents=True)
        outside.touch()
        self.assert_missing_window(outside)
        (self.root / WINDOW).unlink()
        (self.root / WINDOW).symlink_to(outside)
        self.assert_missing_window(self.root / WINDOW)
        self.assert_missing_window(self.alias / WINDOW)

    def test_relative_paths_are_invalid_even_when_they_would_resolve_to_a_source(self):
        data = report(entry(Path("..") / WINDOW, 100, 100), self.policy)
        result = self.check(data)
        self.assertEqual(result.returncode, 1)
        self.assertIn("Expected an absolute source path", result.stderr)

    def test_missing_parent_cannot_be_normalized_away(self):
        self.assert_missing_window(self.root / "missing" / ".." / WINDOW)

    def test_malformed_report_fails(self):
        result = self.check("{")
        self.assertEqual(result.returncode, 1)
        self.assertIn("invalid coverage input", result.stderr)

    def test_requires_exactly_one_app_target(self):
        app = {"name": APP_PRODUCT, "files": [entry(self.root / WINDOW, 100, 100), self.policy]}
        tests = {"name": "MoonRabbitTests.xctest", "files": []}
        result = self.check(json.dumps({"targets": [tests, app]}))
        self.assertEqual(result.returncode, 0, result.stderr)
        for targets in ([], [tests], [app, app]):
            with self.subTest(targets=targets):
                result = self.check(json.dumps({"targets": targets}))
                self.assertEqual(result.returncode, 1)
                self.assertIn("exactly one", result.stderr)

    def test_command_requires_both_input_paths(self):
        result = subprocess.run([sys.executable, "-B", str(COVERAGE_CHECK)], capture_output=True,
                                text=True, timeout=10)
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertIn("usage: check_coverage.py", result.stderr)
