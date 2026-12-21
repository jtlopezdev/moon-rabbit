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
        let full = Array(repeating: UInt8(7), count: 65_536)[...]
        try #require(buffer.append([1], origin: origin) == .schedule)
        for _ in 0..<15 {
            try #require(buffer.append(full, origin: origin) == .schedule)
        }
        try #require(buffer.append(full.dropFirst(2), origin: origin) == .schedule)
        try #require(buffer.append([7], origin: origin) == .joined)
        #expect(buffer.append([2], origin: origin) == .wait)
        let first = buffer.take()
        #expect(first.batch.bytes == [1] && first.wake)
        #expect(buffer.append(full, origin: origin) == .wait)
        let second = buffer.take()
        #expect(second.batch.bytes[...] == full && second.wake)
        #expect(buffer.append(full, origin: origin) == .schedule)
        #expect(!buffer.take().wake)
    }

    @Test
    func onlyTheSameObservationCanJoinAtTheBatchLimit() throws {
        var buffer = PrismOutputBuffer()
        let job = TerminalForegroundJob(shellPID: getpid(), shellGroup: 1, group: 1)
        let origins = (0..<65).map { _ in PrismOutput.Origin(job) }
        for origin in origins.prefix(64) {
            try #require(buffer.append([1], origin: origin) == .schedule)
        }
        #expect(buffer.append([2], origin: origins[63]) == .joined)
        #expect(buffer.append([3], origin: origins[64]) == .wait)
        let first = buffer.take()
        #expect(first.batch.origin === origins[0] && first.wake)
        try #require(buffer.append([3], origin: origins[64]) == .schedule)
        let rest = (1...64).map { _ in buffer.take() }
        for (next, origin) in zip(rest, origins.dropFirst()) {
            #expect(next.batch.origin === origin)
            #expect(!next.wake)
        }
        let expected = Array(repeating: [UInt8(1)], count: 62) + [[1, 2], [3]]
        #expect(rest.map { $0.batch.bytes } == expected)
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
            received += bytes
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
        deliver: @escaping @MainActor @Sendable ([UInt8], PrismOutput.Origin) -> Void,
        finished: @escaping @MainActor @Sendable () -> Void
    ) throws {
        DispatchQueue.global().async {
            for byte in UInt8(0)...65 {
                output.receive([byte], deliver: deliver)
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
        let deliver: @MainActor @Sendable ([UInt8], PrismOutput.Origin) -> Void = { part, _ in
            received += part
            sizes.append(part.count)
        }
        var finished = false
        let finish: @MainActor @Sendable () -> Void = { finished = true }
        DispatchQueue.global().async {
            output.receive(bytes[...], deliver: deliver)
            DispatchQueue.main.async(execute: finish)
        }
        try await waitFor("all output past 1 MiB") { finished }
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
