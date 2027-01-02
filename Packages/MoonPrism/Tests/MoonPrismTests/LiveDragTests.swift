// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

@testable import MoonPrism

struct LiveDragTests {
    @Test
    func wideningAPrintedWrapInSmallStepsReusesTheShorterSecondBuffer() throws {
        let text = "abcdefghijklmnopqr界e\u{301}xyz"
        var session = try terminal(16, 1, history: 4, showing: text + "\r\nX")
        let original = session.document.page.retained
        let start = LivePosition(row: 0, offset: 15)
        var spans = [
            try #require(session.document.selection(from: start, to: .init(row: 1, offset: 5)))
        ]
        session.scroll(by: .max)
        for width in 17...24 {
            try #require(session.resize(try liveSize(width, 1), preserving: &spans))
            let row = session.document.page.retained[0]
            let cut = width == 19 ? 18 : width
            #expect(row.count == cut)
            #expect(row.portion(0..<16).sharesLayout(with: original[0].portion(0..<16)))
            #expect(row.portion(16..<cut).sharesLayout(with: original[1].portion(0..<(cut - 16))))
            #expect(session.viewportContent[0].count == cut)
            let span = try #require(spans.first)
            #expect(
                session.document.text(for: span)?.utf8.elementsEqual("pqr界e\u{301}".utf8) == true)
            #expect(session.export().utf8.elementsEqual((text + "\nX\n").utf8))
        }
    }

    @Test
    func wideningThroughEqualSizedRunsCopiesTheTailWithoutCopyingTheHead() throws {
        let text = "abcdefghijklmno界pqrstuvw"
        var session = try terminal(12, 1, history: 6, showing: text + "\r\nX")
        let original = session.document.page.retained[0].portion(0..<12)
        for width in [13, 14, 15, 16, 17, 20, 24] {
            try #require(session.resize(try liveSize(width, 1)))
            let row = session.document.page.retained[0]
            #expect(row.portion(0..<12).sharesLayout(with: original))
            #expect(row.count == (width == 16 ? 15 : width))
            #expect(session.export() == text + "\nX\n")
        }
    }

    @Test
    func smallDragStepsKeepBothSidesOfEachCutOnTheOriginalBuffer() throws {
        let token = "e\u{301}a界bc😀def"
        let record = String(repeating: "x", count: 21) + token
        var session = try terminal(32, 1, history: 4, showing: record + "\r\nX")
        let source = session.document.page.retained[0]
        let first = LivePosition(row: 0, offset: 21)
        let last = LivePosition(row: 0, offset: record.utf16.count)
        var spans = [try #require(session.document.selection(from: first, to: last))]
        // A cut through 界 or 😀 leaves a gap. The other end of the
        // selection still belongs at the end of the original record.
        let steps = [(30, 30), (28, 27), (26, 26), (24, 23), (22, 22)]
        for (width, cut) in steps + steps.dropLast().reversed() + [(32, 32)] {
            try #require(session.resize(try liveSize(width, 1), preserving: &spans))
            let history = session.document.page.retained
            try #require(history.count == (width == 32 ? 1 : 2))
            #expect(history[0].sharesLayout(with: source.portion(0..<cut)))
            if width < 32 {
                var suffix = source.portion(cut..<32)
                suffix.origin = .wrapped
                #expect(history[1].sharesLayout(with: suffix))
            }
            let span = try #require(spans.first)
            #expect(span.first == first && span.last == session.document.end(of: history.count - 1))
            let text = try #require(session.document.text(for: span))
            #expect(text.utf8.elementsEqual(token.utf8))
            #expect(session.export().utf8.elementsEqual((record + "\nX\n").utf8))
        }
    }

    @Test
    func aReaderOnAWideContinuationFollowsItsStartAcrossZeroAndOneFreeColumn() throws {
        var untracked = try terminal(4, 1, history: 4, showing: "abcd界ef\r\nX")
        var reader = untracked
        reader.scroll(by: 1)
        let steps = [
            (5, ["abcd", "界ef", "X"], 1),
            (4, ["abcd", "界ef", "X"], 1),
            (6, ["abcd界", "ef", "X"], 0),
            (8, ["abcd界ef", "X"], 0),
            (9, ["abcd界ef", "X"], 0),
            (5, ["abcd", "界ef", "X"], 1),
        ]
        for (width, expected, top) in steps {
            let size = try liveSize(width, 1)
            try #require(untracked.resize(size) == true)
            try #require(reader.resize(size) == true)
            #expect(untracked.textRows().map(\.text) == expected)
            #expect(reader.document.viewport == top..<(top + 1))
            let rows = try #require(untracked.document.content(in: reader.document.viewport))
            #expect(reader.viewportContent == rows.lines)
            #expect(reader.viewportJoins == [top == 1])
        }
    }

    @Test
    func aTinySuffixKeepsItsSelectionAfterEvictionAndReleasesStorageOnRestore() throws {
        var session = try terminal(12, 1, history: 2, showing: "abcdefghijkl\r\nX")
        var suffix = session.document.page.retained[0].portion(11..<12)
        suffix.origin = .wrapped
        try #require(session.resize(try liveSize(11, 1)))
        let before = session.document
        #expect(before.page.retained[1].sharesLayout(with: suffix))
        let start = LivePosition(row: 1, offset: 0)
        let span = try #require(before.selection(from: start, to: .init(row: 1, offset: 1)))
        session.expectOutput("\r\nY", exports: "l\nX\nY\n")
        let moved = try #require(session.document.rebased(span, from: before))
        #expect(moved.first == LivePosition(row: 0, offset: 0))
        var spans = [moved]
        try #require(session.resize(try liveSize(11, 3), preserving: &spans))
        #expect(spans == [moved])
        #expect(session.document.text(for: moved) == "l")
        #expect(session.visible == ["l", "X", "Y"])
        #expect(!session.document.page.lines[0].sharesLayout(with: suffix))
        #expect(before.text(for: span) == "l")
    }
}
