# Copyright (c) 2026 James Lopez
# SPDX-License-Identifier: GPL-3.0-or-later

from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest

from script_fixture import ScriptCase


class SourceRuleTests(ScriptCase):
    def check(self, *sources, rule=None, directory="Sources/Policy", filename="Fixture.swift", once=False):
        for source in sources:
            with self.subTest(source=source, path=f"{directory}/{filename}"), TemporaryDirectory() as temporary:
                root = Path(temporary)
                fixture = root / directory / filename
                fixture.parent.mkdir(parents=True)
                fixture.write_text(source, encoding="utf-8")
                result = self.command(CHECKER, root, fixture, status=1 if rule else 0)
                if once:
                    self.assertEqual(result.stderr.count(f"({rule})"), 1, result.stderr)
                elif rule:
                    self.assertIn(f"({rule})", result.stderr)

    def test_value_imports_and_explicit_inputs_pass(self):
        self.check("""import CoreGraphics
import Foundation

let creation = Date(timeIntervalSince1970: 0)
let deadline = Date(timeInterval: 60, since: creation)
let calendar = Calendar(identifier: .gregorian)
let locale = Locale(identifier: "en_US_POSIX")
let zone = TimeZone(secondsFromGMT: 0)
let id = UUID(uuidString: "A27F7FBB-4C2E-4347-B4B4-A35EAB92704F")
let sample = Int.random(in: 1...3, using: &generator)
let element = values.randomElement(using: &generator)
let shuffled = values.shuffled(using: &generator)
values.shuffle(using: &generator)
func location(of rect: CGRect) -> CGPoint { rect.origin }
""")

    def test_import_declarations_cannot_hide_a_platform_dependency(self):
        self.check(
            "private import AppKit",
            "@preconcurrency import AppKit",
            "import class AppKit.NSWindow",
            "import `AppKit`",
            "import /* outer /* inner */ trailing */ AppKit",
            "import class /* Window type */ AppKit.NSWindow",
            "#if os(macOS)\nimport Darwin\n#endif",
            "import Dispatch",
            rule="policy_import",
        )
        self.check("import AppKit", directory="Tests")

    def test_app_dependency_imports_are_restricted_to_their_owners(self):
        for directory, declaration in (
            ("Sources", "import SwiftTerm"),
            ("Sources/PTY", "import class SwiftTerm.LocalProcess"),
            ("Sources/Prism", "#if DEBUG\nimport SwiftTerm\n#endif"),
            ("Sources/SwiftTerm", "import enum SwiftTerm.LocalProcessLaunchDirectory"),
            ("Sources/SwiftTerm", "import enum SwiftTerm.LocalProcessError"),
            ("Sources/SwiftTerm/Nested", "import protocol SwiftTerm.LocalProcessDelegate"),
            ("Sources/SwiftTerm", "import class SwiftTerm.LocalProcess"),
            ("Sources", "import class SwiftTerm.LocalProcess"),
            ("Sources/SwiftTerm", "import SwiftTerm"),
            ("Sources/SwiftTerm", "import class SwiftTerm.Terminal"),
            ("Sources/SwiftTerm", "import class SwiftTerm.LocalProcessTerminalView"),
            ("Sources/SwiftTerm", "#if DEBUG\nimport class `SwiftTerm`.TerminalView\n#endif"),
            ("Sources/SwiftTerm", "import struct SwiftTerm.LocalProcess"),
            ("Sources/SwiftTerm", "import SwiftTerm.LocalProcess"),
            ("Sources/SwiftTerm", "import class SwiftTerm.Nested.LocalProcess"),
            ("Sources/SwiftTermHelpers", "internal import SwiftTerm"),
            ("Sources/Other", "@preconcurrency import class SwiftTerm.TerminalView"),
            ("Sources", "#if MOON_RABBIT_ACCESSIBILITY_TESTS\nimport MoonPrism\n#endif"),
            ("Sources/SwiftTerm", "import struct MoonPrism.Reading"),
            ("Sources", "import `Sparkle`"),
            ("Sources/SwiftTerm", "#if os(macOS)\nimport Sparkle\n#endif"),
        ):
            self.check(declaration, rule="app_dependency_import", directory=directory)

    def test_import_boundary_accepts_its_owners_and_test_targets(self):
        for directory, filename, declaration in (
            ("Sources/Prism", "TerminalSelectionCopy.swift", "import MoonPrism"),
            ("Sources/Prism", "PrismSession.swift", "import MoonPrism"),
            ("Sources/Prism", "PrismViewKey.swift", "import MoonPrism"),
            ("Tests", "Fixture.swift", "import MoonPrism"),
            ("Sources", "TerminalUpdater.swift", "import Sparkle"),
            ("Tests", "Fixture.swift", "import SwiftTerm\nimport Sparkle"),
            ("UITests", "Fixture.swift", "import SwiftTerm"),
            ("Sources", "Fixture.swift", 'import AppKit\nlet text = "import SwiftTerm"'),
        ):
            self.check(declaration, directory=directory, filename=filename)

    def test_moon_prism_adapters_require_the_full_relative_path(self):
        for name in ("TerminalSelectionCopy.swift", "PrismSession.swift", "PrismViewKey.swift"):
            self.check("import MoonPrism", rule="app_dependency_import",
                       directory="Sources/Prism/Nested", filename=name)

    def test_sparkle_owner_matches_the_full_relative_path(self):
        self.check("import Sparkle", rule="app_dependency_import",
                   directory="Sources/Other", filename="TerminalUpdater.swift")

    def test_moon_prism_imports_stay_headless_even_in_inactive_branches(self):
        package = "Packages/MoonPrism"
        for folder in ("Sources/MoonPrism", "Tests/MoonPrismTests"):
            for declaration in (
                "import MoonRabbit", "@testable import SwiftTerm",
                "#if os(macOS)\nimport class AppKit.NSWindow\n#endif",
                "import `SwiftUI`", "import Cocoa",
            ):
                self.check(declaration, rule="prism_import", directory=f"{package}/{folder}")
        self.check("import Testing", rule="prism_import", directory=f"{package}/Sources/MoonPrism")
        self.check("import AppKit", rule="prism_import", directory=package, filename="Package.swift")

    def test_moon_prism_has_serial_state_but_no_shared_mutation_or_implicit_inputs(self):
        library = "Packages/MoonPrism/Sources/MoonPrism"
        self.check("enum State { static var node = 0 }", rule="shared_mutation", directory=library)
        self.check("let next = Int.random(in: 1...9)", rule="policy_effect", directory=library)
        for folder, filename, source in (
            (library, "Screen.swift", "import Swift\nfinal class Screen { var node = 0 }"),
            ("Packages/MoonPrism/Tests/MoonPrismTests", "ScreenTests.swift",
             "import Testing\n@testable import MoonPrism"),
            ("Packages/MoonPrism", "Package.swift", "import PackageDescription"),
        ):
            self.check(source, directory=folder, filename=filename)

    def test_clock_randomness_and_platform_singletons_stay_at_the_boundary(self):
        for expression in (
            "Date()", "Foundation.Date()", "Date.init()", "Date.now", "Foundation.Date.now",
            "ContinuousClock.now", "ContinuousClock().now", "Swift.ContinuousClock().now",
            "_Concurrency.ContinuousClock.now", "_Concurrency.SuspendingClock.now",
            "UUID()", "UUID.init()",
            "Date(timeIntervalSinceNow: 60)", "Foundation.Date.init(timeIntervalSinceNow: 60)",
            "Calendar.current", "Foundation.Calendar.autoupdatingCurrent", "Locale.current",
            "Locale.autoupdatingCurrent", "TimeZone.current", "TimeZone.autoupdatingCurrent",
            "UserDefaults.standard", "Foundation.UserDefaults.standard",
            "Foundation.FileManager.default", "ProcessInfo.processInfo", "Bundle.main",
            "Int.random(in: 1...3)", "values.randomElement()", "values.shuffle()",
            "values.shuffled()", "SystemRandomNumberGenerator()",
        ):
            self.check(f"let value = {expression}", rule="policy_effect")
        self.check("let value = Date()", directory="Tests")

    def test_policy_rejects_reference_clock_and_home_directory_reads_once(self):
        for expression in (
            "Date.timeIntervalSinceReferenceDate", "Foundation.Date.timeIntervalSinceReferenceDate",
            "Date.self.timeIntervalSinceReferenceDate", "(Date).timeIntervalSinceReferenceDate",
            "`Date`.timeIntervalSinceReferenceDate", "Date().timeIntervalSinceReferenceDate",
            "NSDate.timeIntervalSinceReferenceDate", "Foundation.NSDate.timeIntervalSinceReferenceDate",
            "NSDate().timeIntervalSinceReferenceDate",
            "Foundation.NSDate.init(timeIntervalSinceNow: 60).timeIntervalSinceReferenceDate",
            "NSHomeDirectory()", "Foundation.NSHomeDirectory()", "`NSHomeDirectory`()",
            "NSHomeDirectory", "Foundation.NSHomeDirectory", "(NSHomeDirectory)()",
        ):
            source = f"import Foundation\nfunc sample() {{ _ = {expression} }}"
            self.check(source, rule="policy_effect", once=True)
            self.check(source, directory="Sources")

    def test_policy_allows_injected_dates_home_paths_and_unrelated_members(self):
        self.check("""
import Foundation
enum Catalog {
    enum Date { static let timeIntervalSinceReferenceDate = 0.0 }
    static func NSHomeDirectory() -> String { "sample" }
}
func sample(_ date: Date, _ objectDate: NSDate, _ seconds: TimeInterval, _ home: String) {
    _ = date.timeIntervalSinceReferenceDate
    _ = objectDate.timeIntervalSinceReferenceDate
    _ = NSDate(timeIntervalSinceReferenceDate: seconds).timeIntervalSinceReferenceDate
    _ = Date(timeIntervalSince1970: 0).timeIntervalSinceReferenceDate
    _ = Foundation.Date.init(timeIntervalSinceReferenceDate: seconds).timeIntervalSinceReferenceDate
    _ = Date.distantPast.timeIntervalSinceReferenceDate
    _ = Catalog.Date.timeIntervalSinceReferenceDate
    _ = Catalog.NSHomeDirectory()
    _ = Catalog.NSHomeDirectory
    _ = home
}
""")

    def test_implicit_platform_values_with_an_explicit_type_stay_at_the_boundary(self):
        self.check(
            "let calendar: Calendar = .current",
            "let calendar: Calendar? = .current",
            "let calendar: Optional<Foundation.Calendar> = .current",
            "let zone: Foundation.TimeZone = .autoupdatingCurrent",
            "let zone: TimeZone! = .autoupdatingCurrent",
            "let deadline: Date = .init(timeIntervalSinceNow: 60)",
            "let date: Date = .init()",
            "let date: Swift.Optional<Foundation.Date> = .now",
            "func now() -> Date { .now }",
            "func now() -> Date? { .now }",
            "func now() -> Foundation.Date { return .now }",
            "func now(_ urgent: Bool) -> Date { if urgent { return .now }; return .distantPast }",
            "func resolveDate(for date: Date = .now) -> Date { date }",
            "func pick(_ context: Calendar? = .current) -> Calendar? { context }",
            "let readLocale = { () -> Locale in .current }",
            "let readLocale = { () -> Locale in return .autoupdatingCurrent }",
            "func sampleDate() -> Date { let read: () -> Date = { .now }; return read() }",
            "var locale: Locale { .current }",
            "var zone: TimeZone { get { return .current } }",
            rule="policy_effect",
        )
        self.check("let clock: Date = .now", directory="Tests")

    def test_explicit_context_keeps_unrelated_members_and_explicit_inputs_available(self):
        self.check("""
let creation: Date = .init(timeIntervalSince1970: 0)
let calendar: Calendar = .init(identifier: .gregorian)
let unset: Calendar? = .none
let unsetExplicit: Optional<Foundation.Calendar> = .none
enum Version { case current, now }
let selected: Version = .current
let optionalVersion: Version? = .current
func latestVersion() -> Version { .now }
func resolve(_ version: Version = .current) -> Version { version }
let selectVersion = { () -> Version in .now }
func past() -> Date {
    let selection: () -> Version = { return .now }
    _ = selection()
    return creation
}
enum Catalog {
    enum Calendar { case current }
    enum Optional<Value> { case current }
}
let current: Catalog.Calendar = .current
let wrappedDomainType: Swift.Optional<Catalog.Calendar> = .current
let domainWrapper: Catalog.Optional<Foundation.Calendar> = .current
""")

    def test_qualified_domain_types_keep_their_own_members_and_initializers(self):
        self.check("""
enum Catalog {
    enum Calendar { case current }
    struct Date {
        init(timeIntervalSinceNow: Int) {}
    }
}
let calendar = Catalog.Calendar.current
let date = Catalog.Date.init(timeIntervalSinceNow: 0)
""")

    def test_shared_mutable_storage_is_rejected_in_app_sources(self):
        for declaration in (
            "private var counter = 0",
            "@MainActor private var counter = 0",
            "#if os(macOS)\nprivate var counter = 0\n#endif",
            "@MainActor enum Counter { static var value = 0 }",
            "enum Counter { @MainActor private static var value = 0 }",
            "enum Counter { #if os(macOS)\nstatic var value = 0\n#endif\n}",
            "enum Counter { static var value = 0 { didSet {} } }",
            "class Counter { class var value: Int { get { 0 } set {} } }",
        ):
            for directory in ("Sources", "Sources/Policy", "Sources/Helpers"):
                self.check(declaration, rule="shared_mutation", directory=directory)

    def test_shared_mutation_rule_is_scoped_to_app_sources(self):
        for directory in ("Tests", "scripts/quality", "SourcesElsewhere"):
            self.check("private var counter = 0", directory=directory)

    def restricted_to_boundary(self, rule, declarations):
        for declaration in declarations:
            self.check(declaration, rule=rule)
            self.check(declaration, directory="Sources")

    def test_reference_type_declarations_stay_out_of_policy(self):
        self.restricted_to_boundary("policy_reference_type", [
            "final class Configuration {}",
            "actor Cache {}",
            "enum Wrapper { final class Configuration {} }",
            "#if os(macOS)\nactor Cache {}\n#endif",
        ])

    def test_data_and_string_file_loads_stay_at_the_boundary(self):
        self.restricted_to_boundary("policy_effect", [
            "let data = try Data(contentsOf: url)",
            "let data = try Foundation.Data.init(contentsOf: url, options: .mappedIfSafe)",
            "let value = try String(contentsOf: url, encoding: .utf8)",
            "let value = try Swift.String.init(contentsOfFile: path, encoding: .utf8)",
            "let text: String? = try .init(contentsOf: url, encoding: .utf8)",
        ])

    def test_file_load_rule_allows_value_construction_and_domain_types(self):
        self.check("""
let data = Data(bytes)
let text = String(decoding: bytes, as: UTF8.self)
let url = URL(fileURLWithPath: path)
let value = Catalog.Data(contentsOf: bytes)
let other: Catalog.String = .init(contentsOf: text)
""")

    def test_foundation_effect_owners_stay_at_the_boundary(self):
        self.restricted_to_boundary("policy_effect", [
            "let process = Process()",
            "let file = try Foundation.FileHandle(forReadingFrom: url)",
            "let file: FileHandle = .standardInput",
            "let timer = Timer(timeInterval: delay, repeats: false, block: callback)",
            "let timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false, block: callback)",
            "let loop = Foundation.RunLoop.current",
        ])

    def test_foundation_effect_rule_allows_qualified_domain_types(self):
        self.check("""
let process = Model.Process()
let timer = Model.Timer.scheduledTimer(duration: delay)
let file = Model.FileHandle.standardInput
let loop = Model.RunLoop.current
""")

    def test_policy_allows_immutable_shared_values_and_value_updates(self):
        self.check("""
let defaultCount = 4
var increment: Int {
    var base = 0
    base += 1
    return base
}
enum Defaults {
    static let count = 4
    static var increment: Int { get { 1 } }
}
struct Counter {
    private var count = 0
    func next() -> Self {
        var next = self
        if next.count < defaultCount { next.count += 1 }
        return next
    }
}
""")

    def test_unchecked_concurrency_is_rejected_in_app_and_tests(self):
        self.check(
            "final class Fixture: @unchecked Sendable {}",
            "final class Fixture: @unchecked Swift.Sendable {}",
            "nonisolated(unsafe) var sharedState = 0",
            "nonisolated(/* trivia */unsafe) var sharedState = 0",
            rule="unchecked_concurrency", directory="Tests",
        )

    def test_formatter_suppressions_are_rejected(self):
        for directive in (
            "// swift-format-ignore-file",
            "//  swift-format-ignore-file : Spacing",
            "// swift-format-ignore: NoBlockComments",
        ):
            self.check(directive + "\nstruct Fixture {}", rule="format_suppression", directory="Tests")

    def test_comments_and_string_literals_that_are_not_directives_pass(self):
        self.check(r'''
// Documentation for "swift-format-ignore-file", not a directive.
// import AppKit, nonisolated(unsafe), Date()
let quoted = #"import Darwin @unchecked UserDefaults.standard // swift-format-ignore-file"#
nonisolated let constant = 1
''')

    def test_empty_swift_testing_functions_do_not_pass_as_tests(self):
        for attribute in ("@Test", "@Testing.Test()", '@Test("Descriptive title")'):
            self.check(f"{attribute} func emptyTest() {{ /* nothing */ }}", rule="empty_swift_test", directory="Tests")
        self.check("@Test func test() { exercise() }", directory="Tests")
        self.check("func noop() {}", directory="Tests")

    def test_blank_accessible_names_are_rejected(self):
        self.check(
            'control.setAccessibilityLabel("")',
            '(control.setAccessibilityLabel)("")',
            r'control.cell?.setAccessibilityTitle(" \t\n")',
            r'control.setAccessibilityDescription("\u{20}")',
            'image.accessibilityDescription = ""',
            '(image.accessibilityDescription) = ""',
            r'((image.accessibilityDescription)) = ("\u{2066}")',
            'button.image?.accessibilityDescription = ((""))',
            'control.setAccessibilityLabel((" "))',
            r'button.image?.accessibilityDescription = "  \t"',
            'item.accessibilityTitle = #"  "#',
            'control.accessibilityLabel = /* missing */ ""',
            r'control.setAccessibilityLabel("\u{2068} \u{2069}")',
            r'NSImage(systemSymbolName: "bell", accessibilityDescription: "\u{200D}\u{FE0F}")',
            r'override func accessibilityTitle() -> String? { "\u{0}" }',
            'NSImage(systemSymbolName: "bell", accessibilityDescription: #"  "#)',
            'AppKit.NSAccessibilityCustomAction(name: "", handler: action)',
            'AppKit.NSAccessibilityCustomRotor.init(label: "", itemSearchDelegate: search)',
            'override func accessibilityLabel() -> String? { "" }',
            'override func accessibilityTitle() -> String? { return " " }',
            rule="empty_accessible_name", directory="Tests",
        )

    def test_implicit_and_dynamic_accessible_names_are_allowed(self):
        self.check(
            'control.setAccessibilityLabel(nil)',
            'control.setAccessibilityLabel("Find")',
            'control.setAccessibilityLabel(label)',
            '(control.setAccessibilityLabel)(label)',
            'image.accessibilityDescription = nil',
            'image.accessibilityDescription = text',
            '(image.accessibilityDescription) = (nil)',
            '((image.accessibilityDescription)) = (text)',
            '(accessibilityDescription) = ""',
            'image.accessibilityDescription = "" + name',
            'image.accessibilityDescription = ("" + name)',
            'item.accessibilityDescription == ""',
            'let accessibilityDescription = ""',
            'item.title = ""',
            r'control.accessibilityLabel = "\u{2068}المجلد\u{2069}"',
            r'control.setAccessibilityLabel("👩\u{200D}💻")',
            r'control.setAccessibilityLabel("\(label)")',
            'NSImage(systemSymbolName: "bell", accessibilityDescription: nil)',
            'Catalog.NSImage(accessibilityDescription: "")',
            'NSAccessibilityCustomRotor(label: "Prompts", itemSearchDelegate: search)',
            'NSButton(title: "", target: nil, action: nil)',
            'override func accessibilityDescription() -> String? { nil }',
            'func accessibilityTitle() -> String { "" }',
            directory="Tests",
        )

    def test_known_invalid_announcements_are_rejected(self):
        for arguments in (
            "",
            ", userInfo: nil",
            ", userInfo: [:]",
            ", userInfo: [.priority: 50]",
            ", userInfo: [.announcement: 42]",
            ", userInfo: [.announcement: ((42))]",
            ', userInfo: ([.announcement: ""])',
            r', userInfo: [.announcement: " \n "]',
            ', userInfo: [.announcement: ("")]',
            r', userInfo: [.announcement: "\u{202E}\u{2066}\u{2069}"]',
        ):
            call = f"NSAccessibility.post(element: window, notification: .announcementRequested{arguments})"
            self.check(call, rule="invalid_accessibility_announcement", directory="Tests")

    def test_parenthesized_announcements_are_checked(self):
        self.check(
            'NSAccessibility.post(element: view, notification: (.announcementRequested), '
            'userInfo: [.announcement: ""])',
            'NSAccessibility.post(element: view, notification: .announcementRequested, '
            'userInfo: [(.announcement): ""])',
            '(NSAccessibility.post)(element: view, notification: .announcementRequested, '
            'userInfo: [.announcement: ""])',
            '(NSAccessibility).post(element: view, notification: .announcementRequested, '
            'userInfo: [.announcement: ""])',
            rule="invalid_accessibility_announcement", directory="Tests",
        )

    def test_valid_and_dynamic_announcement_payloads_are_allowed(self):
        self.check(
            "NSAccessibility.post(element: view, notification: .valueChanged)",
            'AppKit.NSAccessibility.post(element: window, notification: .announcementRequested, '
            'userInfo: [.announcement: "No matches"])',
            "NSAccessibility.post(element: window, "
            "notification: NSAccessibility.Notification.announcementRequested, "
            'userInfo: [NSAccessibility.NotificationUserInfoKey.announcement: "No matches"])',
            "NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: info)",
            "NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [key: text])",
            "NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [keys.priority: text])",
            "NSAccessibility.post(element: window, notification: names.announcementRequested)",
            'NSAccessibility.post(element: window, notification: (names.announcementRequested), '
            'userInfo: [(.announcement): ""])',
            '(NSAccessibility.post)(element: window, notification: (.announcementRequested), '
            'userInfo: [(.announcement): (text)])',
            "other.post(element: window, notification: .announcementRequested)",
            directory="Tests",
        )


if __name__ == "__main__":
    CHECKER = Path(sys.argv[1]).resolve()
    unittest.main(argv=[sys.argv[0]])
