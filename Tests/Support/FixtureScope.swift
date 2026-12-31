// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKitTesting
import SwiftTerm

@testable import MoonRabbit

/// Install a fresh scope for each case, including every argument of a parameterized test.
/// SuiteTrait attaches it to the suite. TestTrait lets it reach the individual cases.
struct FixtureScope: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> Self? {
        testCase == nil ? nil : self
    }

    func provideScope(
        for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void
    ) async throws {
        try await Fixtures.run(function)
    }
}

@MainActor
private final class Fixtures {
    @TaskLocal static var current: Fixtures?
    private var cleanups: [() -> Void] = []
    private var finished = false

    static func run(_ body: @Sendable () async throws -> Void) async throws {
        let fixtures = Fixtures()
        defer {
            fixtures.finished = true
            while let close = fixtures.cleanups.popLast() { close() }
        }
        try await $current.withValue(fixtures) { try await body() }
    }

    static func register(_ close: @escaping () -> Void) {
        guard let current, !current.finished else {
            preconditionFailure("A scoped fixture needs an active FixtureScope")
        }
        current.cleanups.append(close)
    }
}

/// Use scoped() for the outer fixture. Use a local defer for a narrower lifetime
/// or when the fixture must close before an earlier defer in the test body.
@MainActor
protocol TestFixture {
    func close()
}

extension TestFixture {
    func scoped() -> Self {
        Fixtures.register(close)
        return self
    }
}

extension AppKitHost: TestFixture {}
extension NSWindow: TestFixture {}

extension PreparedWindow: TestFixture {
    func close() { host.close() }
}

extension TerminalWindowController {
    /// A focus watch can outlive the fixture value. Keep the controller and its
    /// weakly referenced application alive until the host returns the window.
    func scopedWindow(at location: SourceLocation = #_sourceLocation) throws -> TerminalWindow {
        Fixtures.register { [appDelegate] in
            withExtendedLifetime(appDelegate) { self.window?.close() }
        }
        return try #require(terminalWindow, sourceLocation: location)
    }
}

extension AppKitHost {
    func checkingIsolation() -> Self {
        Fixtures.register {
            #expect(throws: Never.self) { try self.checkIsolation() }
            self.close()
        }
        return self
    }
}

extension TerminalSession {
    func scoped() -> Self {
        Fixtures.register { self.close() }
        return self
    }
}

extension HostedCommandWindow {
    func openWindow() -> (HostedCommandWindow, TerminalWindowController, TerminalWindow) {
        (scoped(), controller, window)
    }
}

extension AppFixture {
    func sheetParent(at location: SourceLocation = #_sourceLocation) throws -> NSWindow {
        let window = try #require(delegate.controllers.first?.window, sourceLocation: location)
        Fixtures.register { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        return window
    }

    func openSplit(at location: SourceLocation = #_sourceLocation) throws
        -> (
            AppFixture, TerminalWindowController, NSWindow, LocalProcessTerminalView,
            LocalProcessTerminalView
        )
    {
        let (_, controller, window) = try openWindow(sourceLocation: location)
        let left = controller.terminal
        return (self, controller, window, left, try splitRight(in: controller))
    }

    func openController(sourceLocation: SourceLocation = #_sourceLocation) throws
        -> (AppFixture, TerminalWindowController)
    {
        let controller = try #require(
            scoped().delegate.controllers.first, sourceLocation: sourceLocation)
        return (self, controller)
    }

    func openTerminal(sourceLocation: SourceLocation = #_sourceLocation) throws
        -> (AppFixture, LocalProcessTerminalView)
    {
        let (_, controller) = try openController(sourceLocation: sourceLocation)
        return (self, controller.terminal)
    }

    func openWindow(sourceLocation: SourceLocation = #_sourceLocation) throws
        -> (AppFixture, TerminalWindowController, NSWindow)
    {
        let (controller, window) = try scoped().firstWindow(sourceLocation: sourceLocation)
        return (self, controller, window)
    }
}

extension SelectionFixture {
    func scoped(sourceLocation: SourceLocation = #_sourceLocation) -> Self {
        Fixtures.register { close(sourceLocation: sourceLocation) }
        return self
    }
}

extension TerminalWindowTests {
    @discardableResult
    func blockInput(in window: NSWindow, message: String? = nil) throws -> NSWindow {
        let alert = NSAlert()
        if let message { alert.messageText = message }
        alert.beginSheetModal(for: window, completionHandler: nil)
        let sheet = try #require(window.attachedSheet)
        Fixtures.register { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        return sheet
    }

    func temporaryHome() throws -> URL {
        let home = try makeLoginHistoryHome()
        Fixtures.register { try? FileManager.default.removeItem(at: home) }
        return home
    }
}

@MainActor
func privatePasteboard() -> NSPasteboard {
    let board = NSPasteboard.withUniqueName()
    Fixtures.register { board.releaseGlobally() }
    return board
}

@MainActor
func privateDefaults() -> (suite: String, defaults: UserDefaults) {
    let suite = UUID().uuidString
    let defaults = AppFixture.isolatedDefaults(suiteName: suite)
    Fixtures.register { defaults.removePersistentDomain(forName: suite) }
    return (suite, defaults)
}
