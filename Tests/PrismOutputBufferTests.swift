// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Synchronization

@testable import MoonRabbit

@MainActor
struct PrismOutputBufferTests {
    @Test
    func byteBudgetResumesOnlyWhenTheNextPartFits() throws {
        var buffer = PrismOutputBuffer()
        let full = PrismRecord.event(.kitty(Array(repeating: 7, count: 65_536)))
        try #require(buffer.append(.event(.kitty([1]))) == .schedule)
        for _ in 0..<15 {
            try #require(buffer.append(full) == .joined)
        }
        let large = PrismRecord.event(.kitty(Array(repeating: 7, count: 65_408)))
        try #require(buffer.append(large) == .joined)
        try #require(buffer.append(.event(.kitty([7]))) == .joined)
        #expect(buffer.append(.event(.kitty([2]))) == .wait)
        let first = try takePacket(from: &buffer)
        #expect(first.bytes == [1] && first.wake)
        #expect(buffer.append(full) == .wait)
        let second = try takePacket(from: &buffer)
        #expect(second.bytes == Array(repeating: 7, count: 65_536) && second.wake)
        #expect(buffer.append(full) == .joined)
        #expect(buffer.take()?.wake == false)
    }

    private func takePacket(from buffer: inout PrismOutputBuffer) throws -> (
        bytes: [UInt8], wake: Bool
    ) {
        let item = buffer.take()
        let next = try #require(item)
        guard case .event(.kitty(let bytes)) = next.record else {
            Issue.record("Expected notification packet")
            return ([], false)
        }
        return (bytes, next.wake)
    }

    @Test
    func onlyTheSameObservationCanJoinAtTheBatchLimit() throws {
        var buffer = PrismOutputBuffer()
        let job = TerminalForegroundJob(shellPID: getpid(), shellGroup: 1, group: 1)
        let origins = (0..<65).map { _ in PrismOutput.Origin(job) }
        for (index, origin) in origins.prefix(64).enumerated() {
            let result = buffer.append(.clipboard("first", origin))
            try #require(result == (index == 0 ? .schedule : .joined))
        }
        #expect(buffer.append(.clipboard("second", origins[63])) == .joined)
        #expect(buffer.append(.clipboard("third", origins[64])) == .wait)
        let firstItem = buffer.take()
        let first = try #require(firstItem)
        #expect(first.record.watch === origins[0] && first.wake)
        try #require(buffer.append(.clipboard("third", origins[64])) == .joined)
        for index in Array(1...63) + [63, 64] {
            let nextItem = buffer.take()
            let next = try #require(nextItem)
            #expect(next.record.watch === origins[index])
            #expect(!next.wake)
        }
        #expect(buffer.take() == nil)
    }

    @Test
    func foregroundBurstKeepsItsOrderThroughSaturationAndStop() async throws {
        let output = PrismOutput()
        let burst = ForegroundBurst()
        var received = [String]()
        var jobs = [TerminalForegroundJob?]()
        var finished = false
        output.start(
            login: nil, read: { burst.read() },
            deliver: { record in
                if case .clipboard(let text, let origin) = record {
                    received.append(text)
                    jobs.append(origin.job)
                }
            })
        try sendBurst(output, sampled: burst.sampled) {
            finished = true
        }
        #expect(received.isEmpty)
        output.stop()
        try await waitFor("output ahead of the final status") { finished }
        #expect(received == (0...64).map(String.init))
        #expect(jobs == (0...64).map { $0.isMultiple(of: 2) ? burst.job : nil })
        #expect(burst.count == 65)
    }

    private func sendBurst(
        _ output: PrismOutput, sampled: DispatchSemaphore,
        finished: @escaping @MainActor @Sendable () -> Void
    ) throws {
        DispatchQueue.global().async {
            for byte in UInt8(0)...65 {
                output.receive([byte]) { _, origin in [.clipboard(String(byte), origin)] }
            }
            output.afterDelivery(finished)
        }
        // The producer samples a 65th watch before the UI can drain the first 64.
        try #require(sampled.wait(timeout: .now() + 5) == .success)
    }

    @Test
    func oversizedReadIsDeliveredOnceInBoundedParts() async throws {
        let output = PrismOutput()
        output.start(
            login: nil, read: { nil },
            deliver: { _ in Issue.record("Plain text must not queue host effects") })
        defer { output.stop() }
        let bytes: [UInt8] = (0...16).flatMap { Array(repeating: UInt8($0), count: 65_536) } + [255]
        var received = [UInt8]()
        var sizes = [Int]()
        output.receive(bytes[...]) { part, _ in
            received += part
            sizes.append(part.count)
            return []

        }
        #expect(sizes == Array(repeating: 65_536, count: 17) + [1])
        #expect(received.elementsEqual(bytes))
    }
}

private final class ForegroundBurst: Sendable {
    let sampled = DispatchSemaphore(value: 0)
    let job = TerminalForegroundJob(shellPID: getpid(), shellGroup: 1, group: 1)
    private let reads = Mutex(0)
    let consumed = Mutex<[UInt8]>([])

    // An await before this barrier would let the UI drain and mask a stalled producer.
    @MainActor
    func checkBeforeDrawing(_ finished: DispatchSemaphore, closing output: PrismOutput?) throws {
        try #require((output == nil ? finished : sampled).wait(timeout: .now() + 5) == .success)
        if let output {
            output.close()
            #expect(finished.wait(timeout: .now() + 5) == .success)
        }
    }

    func produce(
        _ output: PrismOutput, clipboard: Bool, draw: @escaping @MainActor @Sendable () -> Void
    ) -> DispatchSemaphore {
        let finished = DispatchSemaphore(value: 0)
        DispatchQueue.global().async { [self] in
            for byte in UInt8(0)..<69 {
                output.receive([byte]) { bytes, origin in
                    if clipboard { return [.clipboard("x", origin)] }
                    consumed.withLock { $0 += bytes }
                    return []
                }
                if !clipboard { output.invalidate(draw) }
            }
            finished.signal()
        }
        return finished
    }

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

extension PrismOutputBufferTests {
    @Test(arguments: [(false, 69), (true, 65)])
    func producerProgressBeforeDrawing(clipboard: Bool, sampled: Int) async throws {
        let output = PrismOutput()
        let burst = ForegroundBurst()
        output.start(
            login: nil, read: { burst.read() },
            deliver: { _ in
                if !clipboard { Issue.record("Unexpected host effect") }
            })
        defer { if !clipboard { output.stop() } }
        var draws = 0
        let finished = burst.produce(output, clipboard: clipboard) { draws += 1 }
        try burst.checkBeforeDrawing(finished, closing: clipboard ? output : nil)
        if clipboard {
            #expect(burst.count == sampled)
        } else {
            #expect(burst.consumed.withLock { $0 } == Array(UInt8(0)..<69))
            #expect(burst.count == sampled && draws == 0)
            await drainTerminalCallbacks()
            #expect(draws == 1)
        }
    }

    @Test
    func closeDropsQueuedEffectsAndTheirWatches() async {
        let output = PrismOutput()
        var buffer = PrismOutputBuffer()
        weak var retained: PrismOutput.Origin?
        do {
            let origin = PrismOutput.Origin(nil)
            retained = origin
            #expect(buffer.append(.clipboard("x", origin)) == .schedule)
        }
        #expect(retained != nil)
        let wake = buffer.close()
        #expect(!wake)
        #expect(retained == nil)
        var delivered = false
        output.start(login: nil, read: { nil }, deliver: { _ in delivered = true })
        output.receive([65]) { _, _ in [.title("late", nil)] }
        output.close()
        await drainTerminalCallbacks()
        #expect(!delivered)
    }
}
