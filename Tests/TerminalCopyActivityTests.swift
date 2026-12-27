// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func startupRoutesBothTerminalsToTheApplicationCopyActivity() throws {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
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
            view.show(["hello".map { PrismViewCell(text: String($0)) }], cursor: nil)
            view.setSelectedRange(NSRange(location: 0, length: 5))
            view.copy(NSMenuItem())
            #expect(board.data(forType: .string) == Data("hello".utf8))
        }
        #expect(activity.count(.writeAccepted) == 2)
    }
}

@MainActor
struct TerminalCopyActivityTests {
    @Test
    func startupSelectsTheCorrectPreferencesAndControls() {
        let legacy = UUID().uuidString
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: legacy)
            defaults.removePersistentDomain(forName: suite)
        }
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
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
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
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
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
        let primaryID = UUID().uuidString
        let otherID = UUID().uuidString
        let primary = AppFixture.isolatedDefaults(suiteName: primaryID)
        let other = AppFixture.isolatedDefaults(suiteName: otherID)
        defer {
            primary.removePersistentDomain(forName: primaryID)
            other.removePersistentDomain(forName: otherID)
        }
        saveLayout("/one", in: primary)
        let original = primary.persistentDomain(forName: primaryID) as? NSDictionary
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
        #expect(primary.persistentDomain(forName: primaryID) as? NSDictionary == original)
    }

    private func saveLayout(_ path: String, in defaults: UserDefaults) {
        let group = TerminalWorkspaceSnapshot.Group(directories: [path], selectedTab: 0)
        TerminalWorkspaceStore(defaults: defaults).save(.init(groups: [group]))
    }

    @Test
    func damagedPreferencesNeverStartRecording() {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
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
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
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
