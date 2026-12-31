// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Synchronization

@testable import MoonRabbit

/// Only the detached projector can enter this gate. Wait off the main actor
/// and outside the intake lock. A failed assertion must never hang the host.
private final class HeldProjection: Sendable {
    let entered = Mutex(0)
    let proceed = DispatchSemaphore(value: 0)

    func pauseFirst() {
        let first = entered.withLock { count in
            count += 1
            return count == 1
        }
        guard first else { return }
        if Thread.isMainThread || proceed.wait(timeout: .now() + 8) == .timedOut {
            Issue.record("Find stopped the main actor or never resumed")
        }
    }
}

/// Remove the wrapper before leaving a test. The weak lifetime probe is
/// released only when the cancelled worker has also dropped its completion.
@MainActor
final class FindGate {
    private final class Lifetime {}
    private weak var first: Lifetime?
    private let gate = HeldProjection()
    private let sample: () -> PrismFindSource?
    private(set) var samples: [NSRange] = []
    private(set) var decisions: [TerminalFindAdmission] = []
    var projections: Int { gate.entered.withLock { $0 } }

    init(_ view: PrismTerminalView) {
        sample = view.findSource
        view.findSource = { [weak view, self] in
            guard let source = sample(), let view else { return nil }
            let token = record(view.selectedRange())
            return PrismFindSource(
                cells: 1_000_000,
                page: source.page,
                document: { [gate] in
                    gate.pauseFirst()
                    return source.document()
                },
                commit: { [self, token] scroll, retry in
                    defer { withExtendedLifetime(token) {} }
                    guard let result = source.commit(scroll, retry) else { return nil }
                    decisions.append(result)
                    return result
                })
        }
    }

    private func record(_ range: NSRange) -> Lifetime {
        let token = Lifetime()
        if samples.isEmpty { first = token }
        samples.append(range)
        return token
    }

    func entered() async throws {
        try await waitFor("a held projection") { self.projections > 0 }
        try #require(first != nil)
    }

    func resume(_ view: PrismTerminalView) async throws {
        gate.proceed.signal()
        try await waitFor("worker retirement") { self.first == nil }
        try await view.waitForFind()
        await drainTerminalCallbacks()
    }

    func restore(_ view: PrismTerminalView) {
        gate.proceed.signal()
        view.findSource = sample
    }
}

extension PrismTerminalView {
    func whileFinding<Result>(
        _ start: @autoclosure () throws -> Result,
        perform: (FindGate, Result) async throws -> Void
    ) async throws {
        let gate = FindGate(self)
        defer { gate.restore(self) }
        let result = try start()
        try await gate.entered()
        try await perform(gate, result)
    }
}
