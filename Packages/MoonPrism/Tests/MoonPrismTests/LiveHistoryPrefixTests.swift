// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

struct LiveHistoryPrefixTests {
    private func page(_ lines: [String], limit: Int = 6) throws -> LiveSession {
        let size = try #require(LiveSize(columns: 8, rows: 2))
        var sample = LiveSession(size: size, historyLimit: limit)
        try #require(sample.start() == true)
        _ = sample.receive(Array(lines.joined(separator: "\r\n").utf8)[...])
        return sample
    }

    @Test
    func aRetainedBlockCanStartLaterAfterEviction() throws {
        let before = try page(["zero", "one", "two", "FAIL", "four", "five", "six", "seven"])
        var next = before
        let bytes = Array("\r\neight\r\nnine".utf8)
        for cut in 0...bytes.count {
            next = before
            _ = next.receive(bytes[..<cut])
            _ = next.receive(bytes[cut...])
            #expect(next.retainedLinePrefix(of: before, endingBefore: 5) == 2..<5)
            #expect(next.retainedLinePrefix(of: before, endingBefore: 2) == nil)
        }
        #expect(next.textRows().prefix(3).map(\.text) == ["two", "FAIL", "four"])
        #expect(before.historyCount == 6 && next.historyCount == 6)
        _ = next.receive(Array(String(repeating: "\r\n.", count: 6).utf8)[...])
        #expect(next.retainedLinePrefix(of: before, endingBefore: 5) == nil)
    }

    @Test
    func growingHistoryAndAChangedGridAreDifferent() throws {
        let before = try page(["zero", "one", "two", "three", "four", "five"])
        var next = before
        _ = next.receive(Array("\r\nsix".utf8)[...])
        #expect(next.retainedLinePrefix(of: before, endingBefore: 3) == 0..<3)
        for invalid in [Int.min, -1, 0, 4, Int.max] {
            #expect(next.retainedLinePrefix(of: before, endingBefore: invalid) == nil)
        }
        let wider = try #require(LiveSize(columns: 9, rows: 2))
        _ = next.resize(wider)
        #expect(next.retainedLinePrefix(of: before, endingBefore: 2) == nil)
        next = before
        _ = next.receive(Array("\u{1b}[?1049h".utf8)[...])
        #expect(next.retainedLinePrefix(of: before, endingBefore: 2) == nil)
        next = before
        next.clearHistory()
        #expect(next.retainedLinePrefix(of: before, endingBefore: 2) == nil)
    }

    @Test
    func bothEndsMustBeHardLineBoundaries() throws {
        let before = try page(["12345678A", "two", "three", "four", "five", "six", "seven"])
        #expect(before.retainedLinePrefix(of: before, endingBefore: 1) == nil)
        var next = before
        _ = next.receive(Array("\r\neight".utf8)[...])
        #expect(next.retainedLinePrefix(of: before, endingBefore: 4) == nil)
    }

    @Test
    func siblingWritesAndEqualLookingReplacementsCannotAuthorizeReuse() throws {
        let base = try page(["zero", "one"])
        var first = base
        var second = base
        _ = first.receive(Array("\r\né\r\nFAIL\r\nend\r\n.\r\n.".utf8)[...])
        _ = second.receive(Array("\r\ne\u{301}\r\nFAIL\r\nend\r\n.\r\n.".utf8)[...])
        #expect(first.textRows().map(\.text) == second.textRows().map(\.text))
        #expect(first.retainedLinePrefix(of: second, endingBefore: 4) == nil)
        #expect(first.retainedLinePrefix(of: base, endingBefore: 1) == nil)
        #expect(base.retainedLinePrefix(of: first, endingBefore: 1) == nil)
    }
}
