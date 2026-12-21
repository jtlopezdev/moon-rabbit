// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Synchronization
import Testing

@testable import MoonRabbit

@MainActor
struct PrismRecordTests {
    @Test
    func titleAndStatusBurstsAdvanceBeforeDrawing() async throws {
        let output = PrismOutput()
        defer { output.close() }
        let done = DispatchSemaphore(value: 0)
        var received = [String]()
        var sampled = [TerminalForegroundJob?]()
        let deliver: PrismOutput.Delivery = { record in
            switch record {
            case .title(let text, let job), .status(let text, let job):
                received.append(text)
                sampled.append(job)
            default: Issue.record("Unexpected effect")
            }
        }
        let jobs = observeJobs(output, deliver: deliver)
        sendBurst(output, done: done)
        try requireBeforeDrawing(done)
        #expect(received.isEmpty)
        try await waitFor("all titles and reports") { received.count == jobs.count * 2 }
        #expect(received == (1...130).flatMap { ["title\($0)", "status\($0)"] })
        #expect(sampled == jobs.flatMap { [$0, $0] })
    }

    private func observeJobs(_ output: PrismOutput, deliver: @escaping PrismOutput.Delivery)
        -> [TerminalForegroundJob?]
    {
        let index = Mutex(0)
        let jobs: [TerminalForegroundJob?] = (1...130).map {
            $0 == 67
                ? nil : TerminalForegroundJob(shellPID: getpid(), shellGroup: 1, group: Int32($0))
        }
        output.start(
            login: nil,
            read: {
                index.withLock { i in
                    defer { i += 1 }
                    return jobs[i]
                }
            }, deliver: deliver)
        return jobs
    }

    private func sendBurst(
        _ output: PrismOutput, done: DispatchSemaphore
    ) {
        DispatchQueue.global().async {
            for byte in UInt8(1)...130 {
                output.receive(
                    [byte],
                    consume: { _, origin in
                        [
                            .title("title\(byte)", origin.job),
                            PrismRecord(.text(code: 7501, text: "status\(byte)"), origin: origin),
                        ]
                    })
            }
            done.signal()
        }
    }

    private func requireBeforeDrawing(_ done: DispatchSemaphore) throws {
        try #require(done.wait(timeout: .now() + 3) == .success)
    }

    @Test
    func aTitleDoesNotRetainAProcessWatch() {
        var buffer = PrismOutputBuffer()
        weak var held: PrismOutput.Origin?
        do {
            let origin = PrismOutput.Origin(nil)
            held = origin
            #expect(buffer.append(.title("Question", origin.job)) == .schedule)
        }
        #expect(held == nil)
        _ = buffer.close()
    }
}

extension PrismRecordTests {
    @Test
    func deliveryYieldsBeforeExitWithoutLosingIdenticalTitles() async throws {
        let output = PrismOutput()
        var count = 0
        var seenAtExit = [Int]()
        output.start(login: nil, read: { nil }, deliver: { _ in count += 1 })
        output.receive([1]) { _, _ in Array(repeating: .title("same", nil), count: 260) }
        output.afterDelivery { seenAtExit.append(count) }
        let atYield = await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume(returning: count) }
        }
        #expect((1..<260).contains(atYield))
        try await waitFor("all titles before exit") { !seenAtExit.isEmpty }
        #expect(seenAtExit == [260])
        output.close()
    }

    @Test
    func reentrantCloseCancelsTheTailButPreservesExit() async throws {
        let output = PrismOutput()
        var history = [String]()
        output.start(
            login: nil, read: { nil },
            deliver: { [weak output] _ in
                history.append("record")
                output?.close()
            })
        output.receive([1]) { _, origin in
            [.title("A", nil), PrismRecord(.text(code: 52, text: "later"), origin: origin)]
        }
        output.afterDelivery { history.append("exit") }
        try await waitFor("exit after close") { history.count >= 2 }
        await drainTerminalCallbacks()
        #expect(history == ["record", "exit"])
    }

    @Test
    func mixedRecordsPreserveClipboardAuthorityAcrossExec() throws {
        let sample = TerminalForegroundJob(shellPID: getpid(), shellGroup: 1, group: 1)
        let before = PrismOutput.Origin(sample)
        let after = PrismOutput.Origin(sample)
        var buffer = PrismOutputBuffer()
        let clipboard = PrismReport.text(code: 52, text: "payload")
        #expect(buffer.append(.title("first", nil)) == .schedule)
        #expect(buffer.append(PrismRecord(clipboard, origin: before)) == .joined)
        #expect(buffer.append(.status("working", sample)) == .joined)
        #expect(buffer.append(PrismRecord(clipboard, origin: after)) == .joined)
        #expect(buffer.take()?.record.watch == nil)
        #expect(buffer.take()?.record.watch === before)
        #expect(buffer.take()?.record.watch == nil)
        #expect(buffer.take()?.record.watch === after)
        #expect(buffer.take() == nil)
        #expect(buffer.append(.title("next", sample)) == .schedule)
    }

    @Test
    func tinyRecordsStayBoundedAndWakeOnlyAfterReleasingABatch() throws {
        var buffer = PrismOutputBuffer()
        let tiny = PrismRecord.title("", nil)
        try #require(buffer.append(tiny) == .schedule)
        for _ in 1..<16_384 { try #require(buffer.append(tiny) == .joined) }
        #expect(buffer.append(tiny) == .wait)
        for _ in 1..<256 { #expect(buffer.take()?.wake == false) }
        #expect(buffer.append(tiny) == .wait)
        #expect(buffer.take()?.wake == true)
        #expect(buffer.append(tiny) == .joined)
        #expect(buffer.take()?.wake == false)
    }
}

extension PrismRecordTests {
    @Test
    func firstWatchInAPartiallyFilledBatchCountsAgainstTheLimit() throws {
        var buffer = PrismOutputBuffer()
        try #require(buffer.append(.title("first", nil)) == .schedule)
        for _ in 0..<64 {
            let request = PrismRecord.clipboard("x", PrismOutput.Origin(nil))
            try #require(buffer.append(request) == .joined)
        }
        #expect(buffer.append(.clipboard("y", PrismOutput.Origin(nil))) == .wait)
        #expect(buffer.take()?.wake == false)
        #expect(buffer.take()?.wake == true)
    }

    @Test
    func aPartlyDrainedBatchReleasesItsEntireChargeOnCompletion() throws {
        var buffer = PrismOutputBuffer()
        let half = PrismRecord.title(String(repeating: "x", count: 32_768), nil)
        let full = PrismRecord.event(.kitty(Array(repeating: 1, count: 65_536)))
        try #require(buffer.append(half) == .schedule)
        try #require(buffer.append(half) == .joined)
        for _ in 1..<16 { try #require(buffer.append(full) == .joined) }
        #expect(buffer.append(half) == .wait)
        #expect(buffer.take()?.wake == false)
        #expect(buffer.append(half) == .wait)
        #expect(buffer.take()?.wake == true)
        #expect(buffer.append(full) == .joined)
    }
}
