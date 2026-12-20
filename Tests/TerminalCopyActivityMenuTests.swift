// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func copyActivityControlsWorkInTheNativeApplicationMenu() async throws {
        let fixture = try ActivityFixture()
        defer { fixture.close() }
        let activity = fixture.activity
        for (index, outcome) in TerminalCopyActivity.Outcome.allCases.enumerated() {
            for _ in 0...index { activity.record(outcome) }
        }
        let snapshot = try await inspectActivity(fixture, paused: false, counts: [1, 2, 3, 4])
        activity.record(.writeAccepted)
        try await pressActivityButton("Pause Counting", in: snapshot, fixture: fixture)
        activity.record(.noSelection)
        #expect(activity.isPaused && activity.count(.noSelection) == 2)
        let paused = try await inspectActivity(fixture, paused: true, counts: [2, 2, 3, 4])
        try await pressActivityButton("Reset Counts", in: paused, fixture: fixture)
        #expect(activity.isPaused && activity.count(.writeAccepted) == 0)
        let reset = try await inspectActivity(fixture, paused: true)
        try await pressActivityButton("Resume Counting", in: reset, fixture: fixture)
        #expect(!activity.isPaused)
        activity.record(.writeFailed)
        #expect(activity.count(.writeFailed) == 1)
        let terminal = try #require(fixture.app.delegate.controllers.first?.terminalView)
        #expect(fixture.window.firstResponder === terminal)
        #expect(fixture.window.accessibilityFocusedUIElement as? NSView === terminal)
    }

    @Test
    func copyActivityCanBeDismissedWithoutChangingItsSettings() async throws {
        let fixture = try ActivityFixture()
        defer { fixture.close() }
        fixture.activity.record(.writeAccepted)
        let saved = fixture.defaults.persistentDomain(forName: fixture.suite) as? NSDictionary
        let sheet = try await inspectActivity(fixture, paused: false, counts: [1, 0, 0, 0])
        fixture.app.delegate.newWindow(nil)
        let other = try #require(fixture.app.delegate.controllers.last?.window)
        try #require(other !== fixture.window)
        fixture.app.delegate.windowSelection = {
            TerminalWindowSelection(key: other, main: other, ordered: [other])
        }
        try #require(
            fixture.app.delegate.activeController?.window === other && other.canPresentSheet)
        fixture.menu.update()
        #expect(!fixture.item.isEnabled)
        let action = try #require(fixture.item.action)
        try #require(fixture.app.application.sendAction(action, to: fixture.item.target, from: nil))
        #expect(other.attachedSheet == nil)
        try fixture.app.sendEscape(to: sheet)
        try await waitFor("Escape to close Copy Activity") { fixture.window.attachedSheet == nil }
        fixture.menu.update()
        #expect(fixture.item.isEnabled && !fixture.activity.isPaused)
        #expect(fixture.defaults.persistentDomain(forName: fixture.suite) as? NSDictionary == saved)
    }

    private func inspectActivity(
        _ fixture: ActivityFixture, paused: Bool, counts: [Int] = [0, 0, 0, 0]
    )
        async throws -> NSWindow
    {
        fixture.menu.update()
        try #require(fixture.item.isEnabled && fixture.item.isAccessibilityEnabled())
        fixture.menu.performActionForItem(at: fixture.menu.index(of: fixture.item))
        let window = fixture.window
        try await waitFor("Copy Activity sheet") { window.attachedSheet?.isVisible == true }
        let sheet = try #require(window.attachedSheet)
        let content = try #require(sheet.contentView)
        let values = staticTextValues(in: sheet).joined(separator: "\n").components(
            separatedBy: "\n")
        let visible = textValues(in: content).joined(separator: "\n").components(separatedBy: "\n")
        let expected = [
            paused ? "Counting is paused" : "Counting is on", "Writes accepted  \(counts[0])",
            "No selection  \(counts[1])", "Empty selection  \(counts[2])",
            "Writes failed  \(counts[3])",
        ]
        for label in expected {
            #expect(values.contains(label))
            #expect(visible.contains(label))
        }
        let done = try accessibleAlertButton("Done", in: content)
        #expect(sheet.defaultButtonCell?.controlView === done)
        let reset = try accessibleAlertButton("Reset Counts", in: content)
        #expect(reset.hasDestructiveAction)
        return sheet
    }

    private func pressActivityButton(_ title: String, in sheet: NSWindow, fixture: ActivityFixture)
        async throws
    {
        let content = try #require(sheet.contentView)
        let button = try accessibleAlertButton(title, in: content)
        button.performClick(nil)
        try await waitFor("the activity sheet to close") { fixture.window.attachedSheet == nil }
        await drainTerminalCallbacks()
    }
}

@MainActor
private struct ActivityFixture {
    let suite = UUID().uuidString
    let defaults: UserDefaults
    let activity: TerminalCopyActivity
    let app: AppFixture
    let menu: NSMenu
    let item: NSMenuItem
    let window: NSWindow

    init() throws {
        defaults = AppFixture.isolatedDefaults(suiteName: suite)
        activity = TerminalCopyActivity(defaults: defaults)
        let delegate = TerminalApplicationDelegate(
            launchPlan: shellFixture("IFS= read -r reply"), defaults: AppFixture.isolatedDefaults(),
            makeSession: startupSession)
        #expect(delegate.makeApplicationMenu().item(withTitle: "Copy Activity…") == nil)
        delegate.copyActivity = activity
        let fixture = AppFixture(unlaunched: delegate)
        fixture.finishLaunching()
        do {
            menu = try #require(fixture.application.mainMenu?.items.first?.submenu)
            item = try #require(menu.item(withTitle: "Copy Activity…"))
            window = try #require(delegate.controllers.first?.window)
            app = fixture
        } catch {
            fixture.close()
            throw error
        }
        #if MOON_RABBIT_EXPERIMENTAL
            #expect(Bundle.main.bundleIdentifier == "local.moonrabbit.experimental-tests")
            #expect(menu.item(withTitle: "Quit Experimental Moon Rabbit") != nil)
        #else
            #expect(menu.item(withTitle: "Quit Moon Rabbit") != nil)
        #endif
    }

    func close() {
        if let sheet = window.attachedSheet { window.endSheet(sheet) }
        app.close()
        defaults.removePersistentDomain(forName: suite)
    }
}
