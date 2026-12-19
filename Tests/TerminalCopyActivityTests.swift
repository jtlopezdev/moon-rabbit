// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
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
        let first = delegate.makeTerminalTab(nil)
        defer { first.window?.close() }
        let second = delegate.makeTerminalTab(nil)
        defer { second.window?.close() }
        for controller in [first, second] {
            let view = try #require(controller.terminalView as? SystemAppearanceTerminalView)
            #expect(view.copyActivity === delegate.copyActivity)
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            view.selectionPasteboard = board
            view.feed(text: "hello")
            view.setSelectionRange(start: Position(col: 0, row: 0), end: Position(col: 5, row: 0))
            view.copy(NSMenuItem())
            #expect(board.data(forType: .string) == Data("hello".utf8))
        }
        #if MOON_RABBIT_EXPERIMENTAL
            #expect(delegate.copyActivity?.count(.writeAccepted) == 2)
        #else
            #expect(delegate.copyActivity == nil)
        #endif
    }
}

@MainActor
struct TerminalCopyActivityTests {
    @Test
    func startupSelectsTheCorrectPreferencesAndControls() throws {
        let legacy = UUID().uuidString
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer {
            defaults.removePersistentDomain(forName: legacy)
            defaults.removePersistentDomain(forName: suite)
        }
        defaults.setPersistentDomain(["terminalTheme": "mercuryMist"], forName: legacy)
        let delegate = MoonRabbit.startupDelegate(defaults: defaults, legacyDomain: legacy)
        #if MOON_RABBIT_EXPERIMENTAL
            #expect(delegate.themePreference.selected == .moonRabbit)
            #expect(delegate.updater == nil)
            let activity = try #require(delegate.copyActivity)
            activity.record(.noSelection)
            #expect(defaults.integer(forKey: "copyActivity.noSelection") == 1)
        #else
            #expect(delegate.themePreference.selected == .mercuryMist)
            #expect(delegate.copyActivity == nil)
        #endif
        delegate.themePreference.select(.marsAfterglow)
        #expect(defaults.string(forKey: "terminalTheme") == "marsAfterglow")
        #expect(
            defaults.persistentDomain(forName: legacy)?["terminalTheme"] as? String == "mercuryMist"
        )
    }

    @Test
    func onlyFourTotalsAndThePauseSettingSurviveRelaunch() {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let activity = TerminalCopyActivity(defaults: defaults)
        #expect(!activity.isPaused && activity.count(.writeAccepted) == 0)
        #expect(defaults.persistentDomain(forName: suite)?.isEmpty != false)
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
        let regular = UUID().uuidString
        let trial = UUID().uuidString
        let primary = AppFixture.isolatedDefaults(suiteName: regular)
        let other = AppFixture.isolatedDefaults(suiteName: trial)
        defer {
            primary.removePersistentDomain(forName: regular)
            other.removePersistentDomain(forName: trial)
        }
        saveLayout("/one", in: primary)
        let original = primary.persistentDomain(forName: regular) as? NSDictionary
        #expect(TerminalWorkspaceStore(defaults: other).load() == nil)
        other.set(Data([0xFF]), forKey: "terminalWorkspace")
        #expect(TerminalWorkspaceStore(defaults: other).load() == nil)
        saveLayout("/two", in: other)
        let activity = TerminalCopyActivity(defaults: other)
        for outcome in TerminalCopyActivity.Outcome.allCases { activity.record(outcome) }
        activity.isPaused = true
        activity.reset()
        activity.reset()
        #expect(activity.isPaused)
        #expect(TerminalCopyActivity.Outcome.allCases.allSatisfy { activity.count($0) == 0 })
        #expect(TerminalWorkspaceStore(defaults: other).load()?.directoryCandidates == ["/two"])
        #expect(primary.persistentDomain(forName: regular) as? NSDictionary == original)
    }

    private func saveLayout(_ path: String, in defaults: UserDefaults) {
        let group = TerminalWorkspaceSnapshot.Group(directories: [path], selectedTab: 0)
        TerminalWorkspaceStore(defaults: defaults).save(.init(groups: [group]))
    }

    @Test
    func invalidOrSaturatedTotalsCannotInterruptCopy() {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let activity = TerminalCopyActivity(defaults: defaults)
        defaults.set(Int.max, forKey: "copyActivity.writeAccepted")
        defaults.set(-3, forKey: "copyActivity.noSelection")
        activity.record(.writeAccepted)
        activity.record(.noSelection)
        #expect(activity.count(.writeAccepted) == Int.max)
        #expect(activity.count(.noSelection) == 1)
    }
}
