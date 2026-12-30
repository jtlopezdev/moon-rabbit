// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MoonPrism
import Synchronization
import Testing

@testable import MoonRabbit

private final class ControlledWrite: Sendable {
    private struct State {
        var writes = [[UInt8]]()
        var completions = [@Sendable (Bool) -> Void]()
        var failures = 0
    }
    private let state = Mutex(State())
    var writes: [[UInt8]] { state.withLock { $0.writes } }
    var failures: Int { state.withLock { $0.failures } }
    var completions: [@Sendable (Bool) -> Void] { state.withLock { $0.completions } }

    func writer(limit: Int) -> PrismWriter {
        PrismWriter(
            limit: limit, failed: { self.state.withLock { $0.failures += 1 } },
            submit: { bytes, finish in
                self.state.withLock {
                    $0.writes.append(bytes)
                    $0.completions.append(finish)
                }
            })
    }
}

private func reportingState(writer: PrismWriter) throws -> PrismState {
    let size = try #require(LiveSize(columns: 6, rows: 2))
    var state = PrismState(machine: LiveSession(size: size), writer: writer)
    try #require(state.machine.start() == true)
    _ = state.machine.receive(Array("A\r\nB\r\nC\u{1b}[?1000;1006h".utf8)[...])
    return state
}

extension TerminalWindowTests {
    @Test
    func prismTrackpadRefusalSpendsOnlyWholeLines() throws {
        let press = Array("\u{1b}[<64;3;2M".utf8)
        let transport = ControlledWrite()
        let writer = transport.writer(limit: press.count)
        var state = try reportingState(writer: writer)
        let version = state.mutation
        let partial = LiveWheelSample(
            delta: 3, unitsPerLine: 10, phase: .changed, target: .cell(column: 2, row: 1))
        let large = LiveWheelSample(
            delta: 24, unitsPerLine: 10, phase: .changed, target: .cell(column: 2, row: 1))
        let start = state.machine
        let pending = state.wheel(partial)
        let refused = state.wheel(large)
        #expect(pending.step.action == nil && !pending.admitted)
        #expect(refused.step.action == .report(press + press) && !refused.admitted)
        #expect(refused.observation == .trackpad(large, admitted: false))
        #expect(state.mutation == version && state.machine.scrolledBack == 0)
        #expect(writer.isIdle && transport.writes.isEmpty)
        let accepted = state.wheel(partial)
        try #require(accepted.admitted)
        #expect(accepted.observation == .trackpad(partial, admitted: true))
        verifyWheelReplay([pending, refused, accepted], from: start, press: press)
        writer.drain()
        try #require(transport.writes == [press])
        transport.completions[0](true)
        #expect(writer.isIdle && state.mutation != version)
    }

    private func verifyWheelReplay(
        _ receipts: [PrismWheelReceipt], from start: LiveSession, press: [UInt8]
    ) {
        let replay = start.replay(receipts.map(\.observation))
        #expect(replay.wheelSteps == receipts.map(\.step))
        #expect(replay.effects == [[], [.input(press + press)], [.input(press)]])
    }
}

@MainActor
struct PrismWriterTests {
    @Test
    func refusingAMultiLineWheelPreservesHistoryAndWriterCapacity() throws {
        let press = Array("\u{1b}[<64;3;2M".utf8)
        let transport = ControlledWrite()
        let writer = transport.writer(limit: press.count)
        var state = try reportingState(writer: writer)
        let version = state.mutation
        let refused = state.machine.replay([.wheel(lines: 2, column: 2, row: 1, admitted: false)])
        #expect(refused.effects == [[.input(press + press)]])
        #expect(refused.state.scrolledBack == 0)
        let result = state.wheel(.init(lines: 2, column: 2, row: 1))
        #expect(!result.admitted && result.step.action == .report(press + press))
        #expect(state.mutation == version && state.machine.scrolledBack == 0)
        #expect(writer.isIdle && transport.writes.isEmpty)
        let accepted = state.wheel(.init(lines: 1, column: 2, row: 1))
        try #require(accepted.admitted && accepted.step.action == .report(press))
        writer.drain()
        try #require(transport.writes == [press])
        transport.completions[0](true)
        #expect(writer.isIdle)
    }

    @Test
    func idleOnlyAdmissionRejectsPendingAndActiveWritesWithoutDeferringInput() throws {
        let transport = ControlledWrite()
        let writer = transport.writer(limit: 8)
        try #require(writer.admit([1]))
        #expect(!writer.admit([2], idleOnly: true))
        #expect(transport.writes.isEmpty)
        writer.drain()
        try #require(transport.writes == [[1]])
        #expect(!writer.admit([3], idleOnly: true))
        #expect(writer.enqueue([4]))
        #expect(transport.writes == [[1]])
        transport.completions[0](true)
        try #require(transport.writes == [[1], [4]])
        transport.completions[1](true)
        #expect(transport.writes == [[1], [4]])
        try #require(writer.admit([5], idleOnly: true))
        writer.drain()
        #expect(transport.writes == [[1], [4], [5]])
        #expect(transport.failures == 0)
    }

    @Test
    func blockedWritesRespectTheWholeBudgetAndResumeInOrder() throws {
        let transport = ControlledWrite()
        let writer = transport.writer(limit: 5)
        #expect(writer.enqueue([1, 2]))
        #expect(writer.enqueue([3]))
        #expect(!writer.enqueue([0, 0, 0]))
        #expect(writer.enqueue([3, 4]))
        #expect(!writer.enqueue([5]))
        #expect(transport.writes == [[1, 2]])
        transport.completions[0](true)
        try #require(transport.writes == [[1, 2], [3, 3, 4]])
        #expect(writer.enqueue([5, 6]))
        transport.completions[0](false)
        transport.completions[0](true)
        #expect(transport.failures == 0 && transport.writes.count == 2)
        transport.completions[1](true)
        try #require(transport.writes == [[1, 2], [3, 3, 4], [5, 6]])
        transport.completions[2](true)
        #expect(writer.enqueue([7, 8, 9, 10, 11]))
        #expect(transport.writes.last == [7, 8, 9, 10, 11])
    }

    @Test
    func aFailedWriteMayAlreadyHaveDeliveredBytes() {
        let transport = ControlledWrite()
        let writer = transport.writer(limit: 4)
        #expect(writer.enqueue([1, 2]))
        #expect(writer.enqueue([3, 4]))
        transport.completions[0](false)
        #expect(transport.failures == 1 && transport.writes == [[1, 2]])
        transport.completions[0](false)
        transport.completions[0](true)
        #expect(!writer.enqueue([5]))
        #expect(transport.failures == 1 && transport.writes == [[1, 2]])
    }

    @Test
    func closingDropsQueuedWorkAndDetachesLateCompletions() {
        let transport = ControlledWrite()
        let writer = transport.writer(limit: 2)
        #expect(!writer.enqueue([]))
        #expect(!writer.enqueue([1, 2, 3]))
        #expect(transport.writes.isEmpty)
        #expect(writer.enqueue([1]))
        #expect(writer.enqueue([1]))
        writer.close()
        writer.close()
        transport.completions[0](true)
        transport.completions[0](false)
        #expect(!writer.enqueue([2]))
        #expect(transport.writes == [[1]] && transport.failures == 0)
    }

    @Test
    func lateResultsDoNotRetainTheSessionWriter() {
        let transport = ControlledWrite()
        weak var observed: PrismWriter?
        do {
            let writer = transport.writer(limit: 1)
            observed = writer
            #expect(writer.enqueue([0]))
        }
        #expect(observed == nil)
        transport.completions[0](false)
        #expect(transport.failures == 0)
        #expect(!transport.writer(limit: -1).enqueue([1]))
    }

    @Test
    func synchronousDeliveryDoesNotGrowTheCallStack() throws {
        let pump = InlineWrite()
        let writer = PrismWriter(
            limit: 2, failed: { Issue.record("Unexpected failure") }, submit: pump.submit)
        pump.writer.withLock { $0 = writer }
        defer { pump.writer.withLock { $0 = nil } }
        #expect(writer.enqueue([42]))
        #expect(pump.writes == Array(repeating: [42], count: 256))
        let low = try #require(pump.depths.min())
        let high = try #require(pump.depths.max())
        #expect(low > 0 && high - low <= 4)
    }
}

private final class InlineWrite: Sendable {
    let writer = Mutex<PrismWriter?>(nil)
    private let sent = Mutex<[[UInt8]]>([])
    private let stack = Mutex<[Int]>([])
    var writes: [[UInt8]] { sent.withLock { $0 } }
    var depths: [Int] { stack.withLock { $0 } }

    func submit(_ bytes: [UInt8], _ finish: @escaping @Sendable (Bool) -> Void) {
        sent.withLock { $0.append(bytes) }
        stack.withLock { $0.append(Thread.callStackReturnAddresses.count) }
        if writes.count < 256 { #expect(writer.withLock { $0 }?.enqueue(bytes) == true) }
        finish(true)
        finish(false)
    }
}
