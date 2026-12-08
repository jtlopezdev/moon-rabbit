# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest


class SourceRuleTests(unittest.TestCase):
    def check(self, source, *, policy=True):
        with TemporaryDirectory() as temporary:
            root = Path(temporary)
            directory = root / ("Sources/Policy" if policy else "Tests")
            directory.mkdir(parents=True)
            fixture = directory / "Fixture.swift"
            fixture.write_text(source, encoding="utf-8")
            return subprocess.run(
                [CHECKER, root, fixture], capture_output=True, text=True, timeout=10,
            )

    def rejects(self, source, rule, *, policy=True):
        result = self.check(source, policy=policy)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn(f"({rule})", result.stderr)

    def test_value_imports_and_explicit_inputs_pass(self):
        result = self.check("""import CoreGraphics
import Foundation

let creation = Date(timeIntervalSince1970: 0)
let id = UUID(uuidString: "A27F7FBB-4C2E-4347-B4B4-A35EAB92704F")
let sample = Int.random(in: 1...3, using: &generator)
let element = values.randomElement(using: &generator)
let shuffled = values.shuffled(using: &generator)
values.shuffle(using: &generator)
func location(of rect: CGRect) -> CGPoint { rect.origin }
""")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_import_declarations_cannot_hide_a_platform_dependency(self):
        for declaration in (
            "private import AppKit",
            "@preconcurrency import AppKit",
            "import class AppKit.NSWindow",
            "import `AppKit`",
            "import /* outer /* inner */ trailing */ AppKit",
            "import class /* Window type */ AppKit.NSWindow",
            "#if os(macOS)\nimport Darwin\n#endif",
            "import Dispatch",
        ):
            with self.subTest(declaration=declaration):
                self.rejects(declaration, "policy_import")
        self.assertEqual(self.check("import AppKit", policy=False).returncode, 0)

    def test_clock_randomness_and_platform_singletons_stay_at_the_boundary(self):
        for expression in (
            "Date()", "Foundation.Date()", "Date.init()", "Date.now", "Foundation.Date.now",
            "ContinuousClock.now", "ContinuousClock().now", "UUID()", "UUID.init()",
            "UserDefaults.standard", "Foundation.UserDefaults.standard",
            "Foundation.FileManager.default", "ProcessInfo.processInfo", "Bundle.main",
            "Int.random(in: 1...3)", "values.randomElement()", "values.shuffle()",
            "values.shuffled()", "SystemRandomNumberGenerator()",
        ):
            with self.subTest(expression=expression):
                self.rejects(f"let value = {expression}", "policy_effect")
        self.assertEqual(self.check("let value = Date()", policy=False).returncode, 0)

    def test_unchecked_concurrency_is_rejected_in_app_and_tests(self):
        for declaration in (
            "final class Fixture: @unchecked Sendable {}",
            "final class Fixture: @unchecked Swift.Sendable {}",
            "nonisolated(unsafe) var sharedState = 0",
            "nonisolated(/* trivia */unsafe) var sharedState = 0",
        ):
            with self.subTest(declaration=declaration):
                self.rejects(declaration, "unchecked_concurrency", policy=False)

    def test_formatter_suppressions_are_rejected(self):
        for directive in (
            "// swift-format-ignore-file",
            "//  swift-format-ignore-file : Spacing",
            "// swift-format-ignore: NoBlockComments",
        ):
            with self.subTest(directive=directive):
                self.rejects(directive + "\nstruct Fixture {}", "format_suppression", policy=False)

    def test_comments_and_string_literals_that_are_not_directives_pass(self):
        result = self.check(r'''
// Documentation for "swift-format-ignore-file", not a directive.
// import AppKit, nonisolated(unsafe), Date()
let quoted = #"import Darwin @unchecked UserDefaults.standard // swift-format-ignore-file"#
nonisolated let constant = 1
''')
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_empty_swift_testing_functions_do_not_pass_as_tests(self):
        for attribute in ("@Test", "@Testing.Test()", '@Test("Descriptive title")'):
            with self.subTest(attribute=attribute):
                self.rejects(
                    f"{attribute} func emptyTest() {{ /* nothing */ }}",
                    "empty_swift_test", policy=False,
                )
        self.assertEqual(self.check("@Test func test() { exercise() }", policy=False).returncode, 0)
        self.assertEqual(self.check("func noop() {}", policy=False).returncode, 0)


if __name__ == "__main__":
    CHECKER = Path(sys.argv[1]).resolve()
    unittest.main(argv=[sys.argv[0]])
