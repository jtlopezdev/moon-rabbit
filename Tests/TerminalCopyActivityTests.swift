// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox
import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func startupRoutesBothTerminalsToTheApplicationCopyActivity() throws {
        let defaults = privateDefaults().defaults
        let delegate = MoonRabbit.startupDelegate(
            defaults: defaults, legacyDomain: UUID().uuidString)
        let activity = try #require(delegate.copyActivity)
        #expect(activity.isPaused)
        activity.isPaused = false
        let first = delegate.makeTerminalTab(nil)
        defer { first.window?.close() }
        let second = delegate.makeTerminalTab(nil)
        defer { second.window?.close() }
        for controller in [first, second] {
            let view = try #require(controller.terminalView as? PrismTerminalView)
            #expect(view.copyActivity === delegate.copyActivity)
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            view.clipboard = board
            view.show(["hello".map { prismCell(String($0)) }], cursor: nil)
            view.setSelectedRange(NSRange(location: 0, length: 5))
            view.copy(NSMenuItem())
            #expect(board.data(forType: .string) == Data("hello".utf8))
        }
        #expect(activity.count(.writeAccepted) == 2)
    }
}

@MainActor
final class TerminalCopyActivityTests {
    private let suite = UUID().uuidString
    private lazy var defaults = AppFixture.isolatedDefaults(suiteName: suite)

    isolated deinit { defaults.removePersistentDomain(forName: suite) }

    @Test
    func startupSelectsTheCorrectPreferencesAndControls() {
        let legacy = UUID().uuidString
        defer { defaults.removePersistentDomain(forName: legacy) }
        defaults.setPersistentDomain(["terminalTheme": "mercuryMist"], forName: legacy)
        let delegate = MoonRabbit.startupDelegate(defaults: defaults, legacyDomain: legacy)
        #expect(delegate.themePreference.selected == .mercuryMist)
        #expect(delegate.copyActivity != nil)
        delegate.themePreference.select(.marsAfterglow)
        #expect(defaults.string(forKey: "terminalTheme") == "marsAfterglow")
        #expect(
            defaults.persistentDomain(forName: legacy)?["terminalTheme"] as? String == "mercuryMist"
        )
    }

    @Test
    func startupPausesActivityUntilTheUserResumesIt() throws {
        let legacy = UUID().uuidString
        let delegate = MoonRabbit.startupDelegate(defaults: defaults, legacyDomain: legacy)
        let activity = try #require(delegate.copyActivity)
        #expect(activity.isPaused)
        activity.record(.noSelection)
        activity.runtime.record(.copy, outcome: .noSelection, duration: .zero)
        #expect(activity.count(.noSelection) == 0)
        #expect(activity.runtime.events.isEmpty)
        #expect(defaults.object(forKey: "copyActivity.paused") == nil)
        activity.isPaused = false
        let reopened = MoonRabbit.startupDelegate(defaults: defaults, legacyDomain: legacy)
        let resumed = try #require(reopened.copyActivity)
        #expect(!resumed.isPaused)
        resumed.record(.noSelection)
        #expect(defaults.integer(forKey: "copyActivity.noSelection") == 1)
    }

    @Test
    func standaloneCountsAndPauseDoNotSynthesizeEvents() {
        let activity = TerminalCopyActivity(defaults: defaults)
        #expect(activity.isPaused && activity.count(.writeAccepted) == 0)
        #expect(defaults.persistentDomain(forName: suite)?.isEmpty != false)
        activity.isPaused = false
        activity.record(.writeAccepted)
        activity.record(.writeAccepted)
        activity.record(.noSelection)
        activity.record(.emptySelection)
        activity.record(.writeFailed)
        activity.isPaused = true
        let reopened = TerminalCopyActivity(defaults: AppFixture.isolatedDefaults(suiteName: suite))
        #expect(reopened.isPaused)
        for outcome in TerminalCopyActivity.Outcome.allCases { reopened.record(outcome) }
        let expected: [String: Int] = [
            "copyActivity.writeAccepted": 2, "copyActivity.noSelection": 1,
            "copyActivity.emptySelection": 1, "copyActivity.writeFailed": 1,
            "copyActivity.paused": 1,
        ]
        #expect(defaults.persistentDomain(forName: suite) as? [String: Int] == expected)
    }

    @Test
    func resettingActivityPreservesPauseAndBothWorkspaces() {
        let otherID = UUID().uuidString
        let other = AppFixture.isolatedDefaults(suiteName: otherID)
        defer { other.removePersistentDomain(forName: otherID) }
        saveLayout("/one", in: defaults)
        let original = defaults.persistentDomain(forName: suite) as? NSDictionary
        #expect(TerminalWorkspaceStore(defaults: other).load() == nil)
        other.set(Data([0xFF]), forKey: "terminalWorkspace")
        #expect(TerminalWorkspaceStore(defaults: other).load() == nil)
        saveLayout("/two", in: other)
        let activity = TerminalCopyActivity(defaults: other)
        activity.isPaused = false
        for outcome in TerminalCopyActivity.Outcome.allCases { activity.record(outcome) }
        activity.isPaused = true
        activity.reset()
        activity.reset()
        #expect(activity.isPaused)
        #expect(TerminalCopyActivity.Outcome.allCases.allSatisfy { activity.count($0) == 0 })
        #expect(TerminalWorkspaceStore(defaults: other).load()?.directoryCandidates == ["/two"])
        #expect(defaults.persistentDomain(forName: suite) as? NSDictionary == original)
    }

    private func saveLayout(_ path: String, in defaults: UserDefaults) {
        let group = TerminalWorkspaceSnapshot.Group(directories: [path], selectedTab: 0)
        TerminalWorkspaceStore(defaults: defaults).save(.init(groups: [group]))
    }

    @Test
    func damagedPreferencesNeverStartRecording() {
        for invalid in ["false", 0, Data([0])] as [Any] {
            defaults.set(invalid, forKey: "copyActivity.paused")
            let activity = TerminalCopyActivity(defaults: defaults)
            #expect(activity.isPaused)
            activity.record(.writeAccepted)
            activity.runtime.record(.copy, outcome: .writeAccepted, duration: .zero)
            #expect(activity.count(.writeAccepted) == 0)
            #expect(activity.runtime.events.isEmpty)
        }
    }

    @Test
    func invalidOrSaturatedTotalsCannotInterruptCopy() {
        let activity = TerminalCopyActivity(defaults: defaults)
        activity.isPaused = false
        defaults.set(Int.max, forKey: "copyActivity.writeAccepted")
        defaults.set(-3, forKey: "copyActivity.noSelection")
        activity.record(.writeAccepted)
        activity.record(.noSelection)
        #expect(activity.count(.writeAccepted) == Int.max)
        #expect(activity.count(.noSelection) == 1)
    }
}

extension TerminalWindowTests {
    @Test
    func copyFollowsPaneFocusAfterMenuValidation() async throws {
        let fixture = CopyRoutingFixture().scoped()
        let controller = try #require(fixture.app.delegate.controllers.first)
        let left = controller.terminal
        let right = try fixture.app.splitRight(in: controller)
        let leftText = try await fixture.selectOutput(in: left, board: fixture.left)
        let rightText = try await fixture.selectOutput(in: right, board: fixture.right)
        try #require(leftText != rightText)
        let command = try await CopyMenu(fixture.app, in: controller)
        let before = (left: fixture.left.changeCount, right: fixture.right.changeCount)
        try command.switchFocusAfterValidation(from: right, to: left)
        fixture.expectUntouched(fixture.left, since: before.left)
        fixture.expectActivity(accepted: 0)
        command.chooseCopy()
        try command.checkFocus(left)
        fixture.expectCopy(leftText, on: fixture.left, since: before.left, accepted: 1)
        fixture.expectUntouched(fixture.right, since: before.right)
        let leftAfter = fixture.left.changeCount
        try command.switchFocusAfterValidation(from: left, to: right)
        fixture.expectUntouched(fixture.right, since: before.right)
        try fixture.app.press("c", keyCode: UInt16(kVK_ANSI_C), in: command.window)
        try command.checkFocus(right)
        fixture.expectCopy(rightText, on: fixture.right, since: before.right, accepted: 2)
        #expect(fixture.left.changeCount == leftAfter)
        try await fixture.checkInput(in: [left, right])
    }

    @Test
    func copyRemainsAvailableAfterShellExit() async throws {
        let fixture = CopyRoutingFixture(shellFixture("printf 'finished'; exit 0")).scoped()
        let controller = try #require(fixture.app.delegate.controllers.first)
        let terminal = controller.terminal
        let command = try await CopyMenu(fixture.app, in: controller)
        try await waitFor("the Copy fixture to exit") {
            !terminal.process.running && command.window.title == "Moon Rabbit — Shell exited"
        }
        try fixture.select("finished", in: terminal, board: fixture.left)
        let before = fixture.left.changeCount
        try command.validate(for: terminal)
        try fixture.app.press("c", keyCode: UInt16(kVK_ANSI_C), in: command.window)
        try command.checkFocus(terminal)
        fixture.expectCopy("finished", on: fixture.left, since: before, accepted: 1)
        #expect(command.window.title == "Moon Rabbit — Shell exited")
    }

    @Test
    func findEditorOwnsCopyWhileSearching() async throws {
        let fixture = CopyRoutingFixture().scoped()
        let controller = try #require(fixture.app.delegate.controllers.first)
        let terminal = controller.terminal
        _ = try await fixture.selectOutput(in: terminal, board: fixture.left)
        let command = try await CopyMenu(fixture.app, in: controller)
        let before = fixture.left.changeCount
        try command.validate(for: terminal)
        let field = try enterFindQuery("pane", in: terminal, app: fixture.app)
        let editor = try #require(field.currentEditor() as? NSTextView)
        editor.selectAll(nil)
        try #require(editor.selectedRange().length == 4)
        // Inspect AppKit’s target only. Sending Copy here would use the user’s clipboard.
        try command.validate(for: editor)
        fixture.expectUntouched(fixture.left, since: before)
        fixture.expectActivity(accepted: 0)
        try await fixture.checkInput(in: [terminal])
    }
}
