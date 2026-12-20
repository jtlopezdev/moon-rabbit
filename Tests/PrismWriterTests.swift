// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import Foundation
    import Testing

    @testable import MoonRabbit

    @MainActor
    private final class ControlledWrite {
        var writes = [[UInt8]]()
        var completions = [@MainActor (Bool) -> Void]()
        var failures = 0

        func writer(limit: Int) -> PrismWriter {
            PrismWriter(limit: limit, failed: { self.failures += 1 }, submit: submit)
        }

        private func submit(_ bytes: [UInt8], _ finish: @escaping @MainActor (Bool) -> Void) {
            writes.append(bytes)
            completions.append(finish)
        }
    }

    @MainActor
    struct PrismWriterTests {
        @Test
        func blockedWritesRespectTheWholeBudgetAndResumeInOrder() {
            let transport = ControlledWrite()
            let writer = transport.writer(limit: 5)
            #expect(writer.enqueue([1, 2]))
            #expect(writer.enqueue([3]))
            #expect(!writer.enqueue([0, 0, 0]))
            #expect(writer.enqueue([3, 4]))
            #expect(!writer.enqueue([5]))
            #expect(transport.writes == [[1, 2]])
            transport.completions[0](true)
            #expect(transport.writes == [[1, 2], [3, 3, 4]])
            #expect(writer.enqueue([5, 6]))
            transport.completions[0](false)
            transport.completions[0](true)
            #expect(transport.failures == 0 && transport.writes.count == 2)
            transport.completions[1](true)
            #expect(transport.writes == [[1, 2], [3, 3, 4], [5, 6]])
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
            pump.writer = writer
            #expect(writer.enqueue([42]))
            #expect(pump.writes == Array(repeating: [42], count: 256))
            let low = try #require(pump.depths.min())
            let high = try #require(pump.depths.max())
            #expect(low > 0 && high - low <= 4)
        }
    }

    @MainActor
    private final class InlineWrite {
        weak var writer: PrismWriter?
        var depths = [Int]()
        var writes = [[UInt8]]()

        func submit(_ bytes: [UInt8], _ finish: @escaping @MainActor (Bool) -> Void) {
            writes.append(bytes)
            depths.append(Thread.callStackReturnAddresses.count)
            if writes.count < 256 { #expect(writer?.enqueue(bytes) == true) }
            finish(true)
            finish(false)
        }
    }
#endif
