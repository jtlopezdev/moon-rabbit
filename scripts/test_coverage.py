# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

import json
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest

from check_coverage import APP_PRODUCT, LineCounts, evaluate


ROOT = Path("/checkout")
WINDOW = Path("Sources/Window.swift")
POLICY = Path("Sources/Policy/Launch.swift")
COVERAGE_CHECK = Path(__file__).resolve().with_name("check_coverage.py")


def entry(path, covered, executable, *, root=ROOT):
    return {
        "path": str(root / path),
        "coveredLines": covered,
        "executableLines": executable,
    }


def report(*files, name=APP_PRODUCT):
    return {"targets": [{"name": name, "files": list(files)}]}


class CoverageTests(unittest.TestCase):
    def test_exact_thresholds_pass_and_dependencies_do_not_count(self):
        data = report(entry(WINDOW, 90, 100), entry(POLICY, 100, 100),
                      entry(".build/checkouts/SwiftTerm/View.swift", 0, 1000))
        self.assertEqual(evaluate(data, {WINDOW, POLICY}, ROOT), (LineCounts(190, 200), []))

    def test_overall_threshold_uses_unrounded_counts(self):
        # 94.999% displays as 95.00% in the report.
        data = report(entry(WINDOW, 94_999, 100_000))
        _, issues = evaluate(data, {WINDOW}, ROOT)
        self.assertTrue(any("requires 95%" in issue for issue in issues), issues)

    def test_source_and_policy_thresholds_are_independent(self):
        data = report(entry(WINDOW, 89, 100), entry(POLICY, 999, 1000))
        _, issues = evaluate(data, {WINDOW, POLICY}, ROOT)
        self.assertEqual(len(issues), 2)
        self.assertTrue(any("requires 90%" in issue for issue in issues))
        self.assertTrue(any("requires 100%" in issue for issue in issues))

    def test_missing_file_cannot_disappear_from_denominator_silently(self):
        data = report(entry(WINDOW, 100, 100))
        _, issues = evaluate(data, {WINDOW, POLICY}, ROOT)
        self.assertEqual(issues, [f"{POLICY}: missing from coverage"])

    def test_file_with_no_lines_does_not_fail_if_total_has_lines(self):
        data = report(entry(WINDOW, 1, 1), entry(POLICY, 0, 0))
        self.assertEqual(evaluate(data, {WINDOW, POLICY}, ROOT), (LineCounts(1, 1), []))

    def test_zero_executable_lines_fail(self):
        _, issues = evaluate(report(entry(WINDOW, 0, 0)), {WINDOW}, ROOT)
        self.assertIn("No executable lines", issues[0])

    def test_wrong_target_fails(self):
        with self.assertRaisesRegex(ValueError, "exactly one"):
            evaluate(report(name="MoonRabbitTests.xctest"), {WINDOW}, ROOT)

    def test_duplicate_file_fails(self):
        source = entry(WINDOW, 1, 1)
        with self.assertRaisesRegex(ValueError, "Duplicate coverage"):
            evaluate(report(source, source), {WINDOW}, ROOT)

    def test_invalid_counts_fail(self):
        for covered, executable in [(2, 1), (-1, 1), (True, 1), (0, "1")]:
            with self.subTest(covered=covered, executable=executable):
                with self.assertRaises(ValueError):
                    evaluate(report(entry(WINDOW, covered, executable)), {WINDOW}, ROOT)


class CoverageCommandTests(unittest.TestCase):
    def test_command_enforces_coverage_for_existing_app_sources(self):
        with TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            script = root / "scripts" / COVERAGE_CHECK.name
            script.parent.mkdir()
            shutil.copyfile(COVERAGE_CHECK, script)

            test_file = Path("Tests/WindowTests.swift")
            for path in (WINDOW, test_file):
                (root / path).parent.mkdir()
                (root / path).touch()

            files = root / "swift-files"
            listed = (WINDOW, test_file, Path("Sources/Deleted.swift"))
            files.write_bytes(("\0".join(map(str, listed)) + "\0").encode())
            coverage = root / "coverage.json"
            command = [sys.executable, "-B", str(script), str(coverage), str(files)]
            cases = (
                ("exact threshold", json.dumps(report(entry(WINDOW, 95, 100, root=root))), 0,
                 "95.00% (95/100 lines)"),
                ("below threshold", json.dumps(report(entry(WINDOW, 94, 100, root=root))), 1,
                 "requires 95%"),
                ("malformed report", "{", 1, "invalid coverage input"),
            )
            for name, contents, expected_code, diagnostic in cases:
                with self.subTest(name=name):
                    coverage.write_text(contents, encoding="utf-8")
                    result = subprocess.run(command, cwd=script.parent, capture_output=True,
                                            text=True, timeout=10)
                    self.assertEqual(result.returncode, expected_code, result.stderr)
                    self.assertIn(diagnostic, result.stderr if expected_code else result.stdout)

    def test_command_requires_both_input_paths(self):
        result = subprocess.run([sys.executable, "-B", str(COVERAGE_CHECK)], capture_output=True,
                                text=True, timeout=10)
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertIn("usage: check_coverage.py", result.stderr)
