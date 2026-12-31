// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

@testable import MoonPrism

struct LiveJoinTests {
    @Test
    func firstWideningSharesBothIndependentBuffersAndKeepsWideCutsIntact() throws {
        var session = try terminal(4, 2, history: 8, showing: "abcd\u{1b}[31m界ef\r\nX\r\nY")
        session.scroll(by: .max)
        let first = session.document.page.physicalRow(at: 0).portion(0..<4)
        let second = session.document.page.physicalRow(at: 1).portion(0..<4)
        for width in [8, 5, 8] {
            try #require(session.resize(try liveSize(width, 2)))
            let row = session.document.page.physicalRow(at: 0)
            #expect(row.portion(0..<4).sharesLayout(with: first))
            if width == 5 {
                #expect(session.visible == ["abcd", "界ef"])
                #expect(session.textRows()[0].unused == 1)
            } else {
                #expect(row.portion(4..<8).sharesLayout(with: second))
                #expect(row[5].width == 0 && row[5].style.foreground == .indexed(1))
            }
        }
    }

    @Test
    func repeatedReadsOfALiveJoinReuseTheMaterializedRow() throws {
        var session = try terminal(4, 2, showing: "abcd\u{1b}[31m界ef")
        try #require(session.resize(try liveSize(8, 2)))
        let displayed = LiveRowGrid(cells: session.viewportContent[0])
        let repeated = LiveRowGrid(cells: session.viewportContent[0])
        #expect(displayed.sharesLayout(with: repeated))
        let saved = session
        session.expectOutput("\u{1b}[1;6HZ")
        #expect(session.visible == ["abcdZef", ""])
        #expect(session.textRows()[0].text == "abcd Zef")
        #expect(saved.visible == ["abcd界ef", ""])
    }

    @Test
    func repeatedLogsKeepTheSameOccurrenceAcrossDifferentWrapBoundaries() throws {
        let marker = "target-000000042"
        let line = String(repeating: "a", count: 72) + marker + String(repeating: "z", count: 24)
        var session = try terminal(80, 2, history: 8, showing: line + "\r\n" + line)
        let last = LivePosition(row: 3, offset: 8)
        var ranges = [
            try #require(session.document.selection(from: last, to: .init(row: 2, offset: 72)))
        ]
        let original = session
        let sizes = [
            (120, 2, 1, 72, 1, 88), (53, 6, 4, 19, 4, 35),
            (86, 4, 2, 72, 3, 2), (80, 4, 2, 72, 3, 8),
        ]
        for (width, rows, start, lower, end, upper) in sizes {
            try #require(session.resize(try liveSize(width, 2), preserving: &ranges))
            #expect(session.document.rows.count == rows)
            let span = try #require(ranges.first)
            #expect(span.first == LivePosition(row: start, offset: lower))
            #expect(span.last == LivePosition(row: end, offset: upper))
            #expect(session.document.text(for: span) == marker)
            #expect(session.export() == line + "\n" + line + "\n")
        }
        #expect(original.export() == session.export())
    }

    @Test
    func wideningWithAWideGapAtBothCutsPreservesTheLastPrint() throws {
        let prefix = String(repeating: "x", count: 79)
        let middle = "界" + String(repeating: "y", count: 38)
        let suffix = "😀e\u{301}"
        let line = prefix + middle + suffix
        var session = try terminal(80, 2, showing: line)
        let sizes = [
            (120, prefix + middle, suffix),
            (121, prefix + middle + "😀", "e\u{301}"),
            (81, prefix + "界", String(middle.dropFirst()) + suffix),
            (80, prefix, middle + suffix),
        ]
        for (width, first, second) in sizes {
            try #require(session.resize(try liveSize(width, 2)))
            #expect(session.visible == [first, second])
            #expect(session.viewportJoins == [false, true])
            #expect(session.export().utf8.elementsEqual((line + "\n").utf8))
            var edited = session
            edited.expectOutput("\u{308}")
            #expect(edited.export().utf8.elementsEqual((line + "\u{308}\n").utf8))
        }
    }

    @Test
    func unrelatedThirdRunMaterializesWithoutChangingItsSources() throws {
        let text = "abcdefghijkl"
        var session = try terminal(4, 2, history: 4, showing: text)
        let original = session
        try #require(session.resize(try liveSize(12, 2)))
        #expect(session.visible == [text, ""])
        session.expectOutput("\u{1b}[1;5H\u{1b}[3P")
        #expect(session.visible == ["abcdhijkl", ""])
        #expect(original.export() == text + "\n")
    }

    @Test
    func onlyTinyTailsReleaseTheSecondBuffer() throws {
        let original = try terminal(8, 2, history: 8, showing: "abcdefghijklmnop\r\nX\r\nY")
        let second = original.document.page.physicalRow(at: 1)
        for width in [9, 10] {
            var session = original
            try #require(session.resize(try liveSize(width, 2)))
            let row = session.document.page.physicalRow(at: 0)
            let tail = row.portion(8..<width)
            #expect(tail.sharesLayout(with: second.portion(0..<(width - 8))) == (width == 10))
            #expect(session.export() == "abcdefghijklmnop\nX\nY\n")
        }
    }

}

// Storage identity governs rebasing even when visible text is unchanged.
extension LiveJoinTests {
    @Test
    func matchingHeadsNeverHideDifferentTails() throws {
        let base = try terminal(4, 2, history: 8, showing: "abcd")
        func joined(_ tail: String) throws -> LiveSession {
            var copy = base
            copy.expectOutput(tail + "\r\nX\r\nY")
            copy.scroll(by: .max)
            try #require(copy.resize(try liveSize(8, 2)))
            return copy
        }
        let first = try joined("efgh")
        let other = try joined("ijkl")
        let twin = try joined("efgh")
        let point = LivePosition(row: 0, offset: 4)
        let span = try #require(first.document.selection(from: point, to: .init(row: 0, offset: 8)))
        #expect(!first.sharesViewportRows(0..<1, with: twin))
        #expect(twin.document.rebased(span, from: first.document) == nil)
        var scrolled = first
        scrolled.scroll(by: .min)
        #expect(scrolled.document.rebased(span, from: first.document) == span)
        #expect(first.sharesViewportRows(0..<1, with: first))
        #expect(!first.sharesViewportRows(0..<1, with: other))
        #expect(first.visible == ["abcdefgh", "X"])
        #expect(other.visible == ["abcdijkl", "X"])
    }

    @Test
    func growingTheScreenRestoresAJoinedRowOnce() throws {
        var session = try terminal(4, 1, history: 6, showing: "abcdefgh\r\nX")
        try #require(session.resize(try liveSize(8, 1)))
        let before = session
        let start = LivePosition(row: 0, offset: 3)
        var spans = [
            try #require(before.document.selection(from: start, to: .init(row: 0, offset: 6)))
        ]
        try #require(session.resize(try liveSize(8, 2), preserving: &spans))
        let span = try #require(spans.first)
        let live = session.document
        #expect(live.text(for: span) == "def")
        let first = LiveRowGrid(cells: session.viewportContent[0])
        let second = LiveRowGrid(cells: session.viewportContent[0])
        #expect(first.sharesLayout(with: second))
        #expect(session.visible == ["abcdefgh", "X"])
        #expect(session.document.rebased(span, from: live) == span)
        session.expectOutput("\u{1b}[1;5He")
        #expect(session.visible == ["abcdefgh", "X"])
        #expect(session.document.rebased(span, from: live) == nil)
        session.expectOutput("\u{1b}[1;4H!?")
        #expect(session.visible == ["abc!?fgh", "X"])
        #expect(before.export() == "abcdefgh\nX\n")
    }
}
