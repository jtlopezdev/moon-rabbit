// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// One recorder for the entire experimental app. Sequence numbers describe completion order,
/// including when an AppKit action dispatches another action before it returns.
@MainActor
final class TerminalRuntimeLog {
    enum Action: String, Codable, CaseIterable {
        case copy, keepVisibleText, readerCopy, readerFind
        case findNext, findPrevious, useSelectionForFind, exportScrollback
    }

    enum Outcome: String, Codable, CaseIterable {
        case writeAccepted, writeFailed, noSelection, emptySelection, staleTarget
        case retained, unavailable, exceedsLimit, found, noMatch, dispatched, emptyViewport,
            captured
    }

    /// A closed schema. The return value of a measured action never enters the encoder.
    struct Event: Codable, Equatable {
        let sequence: Int
        let action: Action
        let outcome: Outcome
        let microseconds: Int
    }

    static let capacity = 256
    private static let key = "engineActivity.v1"
    private static let pauseKey = "copyActivity.paused"
    private let defaults: UserDefaults
    private(set) var events: [Event]
    private var generation: UInt = 0

    init(defaults: UserDefaults) {
        self.defaults = defaults
        events = Self.restoredEvents(in: defaults)
    }

    var isPaused: Bool {
        get { defaults.bool(forKey: Self.pauseKey) }
        set {
            if newValue { generation &+= 1 }
            defaults.set(newValue, forKey: Self.pauseKey)
        }
    }

    func clear() {
        generation &+= 1
        events.removeAll()
        defaults.removeObject(forKey: Self.key)
    }

    func measure<Value>(_ action: Action, _ operation: () -> (Value, Outcome)) -> Value {
        guard !isPaused else { return operation().0 }
        let started = generation
        let start = ContinuousClock.now
        let (result, outcome) = operation()
        let elapsed = start.duration(to: .now)
        // A clear or pause inside a nested event loop retires all outstanding measurements.
        if generation == started {
            record(action, outcome: outcome, duration: elapsed)
        }
        return result
    }

    func record(_ action: Action, outcome: Outcome, duration: Duration) {
        guard !isPaused else { return }
        if events.last?.sequence == Int.max - 1 { clear() }
        let next = (events.last?.sequence ?? 0) + 1
        if events.count == Self.capacity { events.removeFirst() }
        events.append(
            Event(
                sequence: next, action: action, outcome: outcome,
                microseconds: Self.microseconds(duration)))
        if let data = try? JSONEncoder().encode(events) { defaults.set(data, forKey: Self.key) }
    }

    private static func microseconds(_ duration: Duration) -> Int {
        let parts = max(duration, .zero).components
        let fraction = Int(parts.attoseconds / 1_000_000_000_000)
        guard parts.seconds <= (Int.max - fraction) / 1_000_000 else { return .max }
        return Int(parts.seconds) * 1_000_000 + fraction
    }

    private static func restoredEvents(in defaults: UserDefaults) -> [Event] {
        guard let data = defaults.data(forKey: key), data.count <= capacity * 160,
            let entries = try? JSONDecoder().decode([Event].self, from: data),
            entries.count <= capacity
        else { return [] }
        var previous = 0
        for event in entries {
            guard event.sequence > previous, event.sequence < Int.max, event.microseconds >= 0
            else { return [] }
            previous = event.sequence
        }
        return entries
    }
}
