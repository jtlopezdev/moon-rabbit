// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MoonRabbit

@MainActor
struct TerminalRuntimeLogTests {
    private let key = "engineActivity.v2"

    @Test
    func onlyTheFourAllowedFieldsSurviveRelaunch() throws {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let log = TerminalRuntimeLog(defaults: defaults)
        log.isPaused = false
        let secret = "synthetic /a/b 🐇"
        let result = log.measure(.keepVisibleText) { (secret, .retained) }
        #expect(result == secret)
        let domain = try #require(defaults.persistentDomain(forName: suite))
        #expect(Set(domain.keys) == [key, "copyActivity.paused"])
        let bytes = try #require(domain[key] as? Data)
        #expect(!String(decoding: bytes, as: UTF8.self).contains("synthetic"))
        let rows = try #require(JSONSerialization.jsonObject(with: bytes) as? [[String: Any]])
        #expect(rows.count == 1)
        let row = try #require(rows.first)
        #expect(Set(row.keys) == ["sequence", "action", "outcome", "microseconds"])
        #expect(row["action"] as? String == "keepVisibleText")
        #expect(row["outcome"] as? String == "retained")
        #expect(row["sequence"] as? Int == 1)
        #expect(try #require(row["microseconds"] as? Int) >= 0)
        let reopened = TerminalRuntimeLog(defaults: AppFixture.isolatedDefaults(suiteName: suite))
        #expect(reopened.events == log.events)
    }

    @Test
    func retainsTheLatest256OutcomesAndContinuesAfterRelaunch() {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let log = TerminalRuntimeLog(defaults: defaults)
        log.isPaused = false
        for index in 1...257 {
            log.record(.findPrevious, outcome: .dispatched, duration: .microseconds(index))
        }
        let restored = TerminalRuntimeLog(defaults: AppFixture.isolatedDefaults(suiteName: suite))
        #expect(restored.events.map(\.microseconds) == Array(2...257))
        restored.record(.readerFind, outcome: .noMatch, duration: .seconds(1) + .nanoseconds(1_999))
        #expect(restored.events.map(\.sequence) == Array(3...258))
        #expect(restored.events.last?.microseconds == 1_000_001)
        #expect(restored.events.last?.outcome == .noMatch)
    }

    @Test
    func pausingAndClearingTakeEffectInsideAnAction() {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let log = TerminalRuntimeLog(defaults: defaults)
        log.isPaused = false
        log.measure(.copy) {
            log.isPaused = true
            let value = log.measure(.keepVisibleText) { ("still works", .retained) }
            #expect(value == "still works")
            log.record(.readerCopy, outcome: .writeAccepted, duration: .zero)
            log.isPaused = false
            return ((), .writeAccepted)
        }
        #expect(log.events.isEmpty)
        log.measure(.findNext) {
            log.clear()
            log.record(.exportScrollback, outcome: .captured, duration: .zero)
            return ((), .dispatched)
        }
        #expect(log.events.map(\.sequence) == [1])
        #expect(log.events.map(\.action) == [.exportScrollback])
        let restored = TerminalRuntimeLog(defaults: defaults)
        #expect(restored.events == log.events)
    }

    @Test
    func recordsInCompletionOrderAndDoesNotCollapseRepeatedActions() {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let log = TerminalRuntimeLog(defaults: defaults)
        log.isPaused = false
        var calls = 0
        log.measure(.keepVisibleText) {
            for _ in 0..<2 {
                log.measure(.readerCopy) {
                    calls += 1
                    return ((), .writeAccepted)
                }
            }
            return ((), .retained)
        }
        #expect(calls == 2)
        #expect(log.events.map(\.sequence) == [1, 2, 3])
        #expect(log.events.map(\.action) == [.readerCopy, .readerCopy, .keepVisibleText])
    }

    @Test
    func clearIsIdempotentAndPreservesOtherPreferences() {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let log = TerminalRuntimeLog(defaults: defaults)
        log.isPaused = false
        defaults.set(19, forKey: "copyActivity.writeAccepted")
        log.record(.copy, outcome: .emptySelection, duration: .zero)
        log.isPaused = true
        #expect(TerminalRuntimeLog(defaults: defaults).isPaused)
        log.clear()
        log.clear()
        #expect(log.events.isEmpty)
        #expect(defaults.object(forKey: key) == nil)
        #expect(defaults.bool(forKey: "copyActivity.paused"))
        #expect(defaults.integer(forKey: "copyActivity.writeAccepted") == 19)
    }

    @Test
    func corruptHistoryCannotInterruptTheNextAction() throws {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let event = TerminalRuntimeLog.Event(
            sequence: 1, action: .copy, outcome: .writeFailed, microseconds: 19)
        let duplicate = try JSONEncoder().encode([event, event])
        let invalid = try JSONEncoder().encode([
            TerminalRuntimeLog.Event(
                sequence: .max, action: .copy, outcome: .noSelection, microseconds: 5)
        ])
        for badData in [duplicate, invalid, Data([0xff]), Data(repeating: 32, count: 100_000)] {
            defaults.set(badData, forKey: key)
            let log = TerminalRuntimeLog(defaults: defaults)
            log.isPaused = false
            #expect(log.events.isEmpty)
            let result = log.measure(.copy) { (180, .noSelection) }
            #expect(result == 180)
            #expect(log.events.map(\.sequence) == [1])
        }
    }

    @Test
    func elapsedMicrosecondsClampInsteadOfOverflowing() {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let log = TerminalRuntimeLog(defaults: defaults)
        log.isPaused = false
        log.record(.copy, outcome: .noSelection, duration: .seconds(-3))
        log.record(.copy, outcome: .writeFailed, duration: .seconds(Int.max))
        #expect(log.events.map(\.microseconds) == [0, Int.max])
    }
}

extension TerminalRuntimeLogTests {
    @Test
    func keptSelectionUpgradesTheExistingTrialAndClearRemovesBothVersions() throws {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let legacy = "engineActivity.v1"
        let data = Data(
            #"[{"sequence":7,"action":"keepVisibleText","outcome":"retained","microseconds":1}]"#
                .utf8)
        defaults.set(data, forKey: legacy)
        let log = TerminalRuntimeLog(defaults: defaults)
        log.isPaused = false
        #expect(log.events.map(\.sequence) == [7])
        log.record(.keepSelection, outcome: .retained, duration: .zero)
        #expect(defaults.object(forKey: legacy) == nil)
        let restored = TerminalRuntimeLog(defaults: defaults)
        #expect(restored.events.map(\.sequence) == [7, 8])
        #expect(restored.events.map(\.action) == [.keepVisibleText, .keepSelection])
        defaults.set(data, forKey: legacy)
        // A rollback can start a distinct v1 history after the original was upgraded.
        let resumed = TerminalRuntimeLog(defaults: defaults)
        resumed.record(.readerFind, outcome: .found, duration: .zero)
        #expect(defaults.data(forKey: legacy) == data)
        #expect(resumed.events.map(\.sequence) == [7, 8, 9])
        resumed.clear()
        #expect(defaults.object(forKey: legacy) == nil)
        #expect(TerminalRuntimeLog(defaults: defaults).events.isEmpty)
    }
}
