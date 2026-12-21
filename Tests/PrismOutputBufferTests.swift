// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Synchronization
import Testing

@testable import MoonRabbit

@MainActor
struct PrismOutputBufferTests {
    @Test
    func byteBudgetResumesOnlyWhenTheNextPartFits() throws {
        var buffer = PrismOutputBuffer()
        let origin = PrismOutput.Origin(nil)
        let full = PrismEffect.packet(Array(repeating: 7, count: 65_536))
        try #require(buffer.append(.packet([1]), origin: origin) == .schedule)
        for _ in 0..<15 {
            try #require(buffer.append(full, origin: origin) == .schedule)
        }
        try #require(
            buffer.append(.packet(Array(repeating: 7, count: 65_408)), origin: origin)
                == .schedule)
        try #require(buffer.append(.packet([7]), origin: origin) == .joined)
        #expect(buffer.append(.packet([2]), origin: origin) == .wait)
        let first = buffer.take()
        #expect(first.batch.effects == [.packet([1])] && first.wake)
        #expect(buffer.append(full, origin: origin) == .wait)
        let second = buffer.take()
        #expect(second.batch.effects == [full] && second.wake)
        #expect(buffer.append(full, origin: origin) == .schedule)
        #expect(!buffer.take().wake)
    }

    @Test
    func onlyTheSameObservationCanJoinAtTheBatchLimit() throws {
        var buffer = PrismOutputBuffer()
        let job = TerminalForegroundJob(shellPID: getpid(), shellGroup: 1, group: 1)
        let origins = (0..<65).map { _ in PrismOutput.Origin(job) }
        for origin in origins.prefix(64) {
            try #require(buffer.append(.packet([1]), origin: origin) == .schedule)
        }
        #expect(buffer.append(.packet([2]), origin: origins[63]) == .joined)
        #expect(buffer.append(.packet([3]), origin: origins[64]) == .wait)
        let first = buffer.take()
        #expect(first.batch.origin === origins[0] && first.wake)
        try #require(buffer.append(.packet([3]), origin: origins[64]) == .schedule)
        let rest = (1...64).map { _ in buffer.take() }
        for (next, origin) in zip(rest, origins.dropFirst()) {
            #expect(next.batch.origin === origin)
            #expect(!next.wake)
        }
        let expected =
            Array(repeating: [PrismEffect.packet([1])], count: 62)
            + [[.packet([1]), .packet([2])], [.packet([3])]]
        #expect(rest.map { $0.batch.effects } == expected)
    }

    @Test
    func foregroundBurstKeepsItsOrderThroughSaturationAndStop() async throws {
        let output = PrismOutput()
        let burst = ForegroundBurst()
        output.start(login: nil) { burst.read() }
        var received = [UInt8]()
        var jobs = [TerminalForegroundJob?]()
        var finished = false
        try sendBurst(output, sampled: burst.sampled) { bytes, origin in
            for case .report(.kittyNotification(let part)) in bytes { received += part }
            jobs.append(origin.job)
        } finished: {
            finished = true
        }
        #expect(received.isEmpty)
        output.stop()
        try await waitFor("output ahead of the final status") { finished }
        #expect(received == Array(UInt8(0)...64))
        #expect(jobs == (0...64).map { $0.isMultiple(of: 2) ? burst.job : nil })
        #expect(burst.count == 65)
    }

    private func sendBurst(
        _ output: PrismOutput, sampled: DispatchSemaphore,
        deliver: @escaping @MainActor @Sendable ([PrismEffect], PrismOutput.Origin) -> Void,
        finished: @escaping @MainActor @Sendable () -> Void
    ) throws {
        DispatchQueue.global().async {
            for byte in UInt8(0)...65 {
                output.receive([byte], consume: { [.packet(Array($0))] }, deliver: deliver)
            }
            DispatchQueue.main.async(execute: finished)
        }
        // The producer must get past the old 16-slot limit without a UI turn.
        try #require(sampled.wait(timeout: .now() + 5) == .success)
    }

    @Test
    func oversizedReadIsDeliveredOnceInBoundedParts() async throws {
        let output = PrismOutput()
        output.start(login: nil) { nil }
        defer { output.stop() }
        let bytes: [UInt8] = (0...16).flatMap { Array(repeating: UInt8($0), count: 65_536) } + [255]
        var received = [UInt8]()
        var sizes = [Int]()
        output.receive(bytes[...]) { part in
            received += part
            sizes.append(part.count)
            return []
        } deliver: { _, _ in
            Issue.record("Plain text must not queue host effects")
        }
        #expect(sizes == Array(repeating: 65_536, count: 17) + [1])
        #expect(received.elementsEqual(bytes))
    }
}

private final class ForegroundBurst: Sendable {
    let sampled = DispatchSemaphore(value: 0)
    let job = TerminalForegroundJob(shellPID: getpid(), shellGroup: 1, group: 1)
    private let reads = Mutex(0)

    var count: Int { reads.withLock { $0 } }

    func read() -> TerminalForegroundJob? {
        let index = reads.withLock { count in
            defer { count += 1 }
            return count
        }
        if index == 64 { sampled.signal() }
        return index.isMultiple(of: 2) ? job : nil
    }
}

extension PrismEffect {
    static func packet(_ bytes: [UInt8]) -> Self { .report(.kittyNotification(bytes)) }
}

extension PrismOutputBufferTests {
    @Test
    func plainTextCrossesSixtyNineObservationsWithoutAMainTurn() async throws {
        let output = PrismOutput()
        let burst = ForegroundBurst()
        output.start(login: nil) { burst.read() }
        defer { output.stop() }
        let consumed = Mutex<[UInt8]>([])
        let finished = DispatchSemaphore(value: 0)
        var draws = 0
        let draw: @MainActor @Sendable () -> Void = { draws += 1 }
        DispatchQueue.global().async {
            for byte in UInt8(0)..<69 {
                output.receive([byte]) { bytes in
                    consumed.withLock { $0 += bytes }
                    return []
                } deliver: { _, _ in
                    Issue.record("Unexpected host effect")
                }
                output.invalidate(draw)
            }
            finished.signal()
        }
        try requireProducerBeforeDraw(finished)
        #expect(consumed.withLock { $0 } == Array(UInt8(0)..<69))
        #expect(burst.count == 69 && draws == 0)
        await drainTerminalCallbacks()
        #expect(draws == 1)
    }

    // The assertion would be vacuous if an await let the UI drain first.
    private func requireProducerBeforeDraw(_ finished: DispatchSemaphore) throws {
        try #require(finished.wait(timeout: .now() + 5) == .success)
    }

    @Test
    func closeReleasesTheProducerWithoutAnotherMainTurn() throws {
        let output = PrismOutput()
        let burst = ForegroundBurst()
        output.start(login: nil) { burst.read() }
        let finished = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            for byte in UInt8(0)..<69 {
                output.receive([byte], consume: { _ in [.bell] }, deliver: { _, _ in })
            }
            finished.signal()
        }
        try #require(burst.sampled.wait(timeout: .now() + 5) == .success)
        output.close()
        #expect(finished.wait(timeout: .now() + 5) == .success)
        #expect(burst.count == 65)
    }
}

extension PrismOutputBufferTests {
    @Test
    func closeDropsQueuedEffectsAndTheirWatches() async {
        let output = PrismOutput()
        output.start(login: nil) { nil }
        var buffer = PrismOutputBuffer()
        weak var retained: PrismOutput.Origin?
        do {
            let origin = PrismOutput.Origin(nil)
            retained = origin
            #expect(buffer.append(.bell, origin: origin) == .schedule)
        }
        #expect(retained != nil)
        let wake = buffer.close()
        #expect(!wake)
        #expect(retained == nil)
        var delivered = false
        output.receive(
            [65], consume: { _ in [.title("late")] }, deliver: { _, _ in delivered = true })
        output.close()
        await drainTerminalCallbacks()
        #expect(!delivered)
    }
}
