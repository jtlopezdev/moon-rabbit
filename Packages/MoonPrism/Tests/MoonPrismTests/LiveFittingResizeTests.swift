// Copyright (c) 2027 James Lopez
// SPDX-License-Identifier: MPL-2.0

@testable import MoonPrism

struct LiveFittingResizeTests {
    private let csi = "\u{1b}["

    @Test
    func fittingRowsKeepTheWrappedHistoryRingAndSelectedSpelling() throws {
        let lines = ["A", "B", "C", "D", "界e\u{301}", "F", "G", "H"]
        let output = lines.map { $0 + "\(csi)44m\(csi)K\(csi)m" }.joined(separator: "\r\n")
        var session = try terminal(8, 3, history: 3, showing: output)
        session.scroll(by: 2)
        let held = session
        let old = held.document
        let start = LivePosition(row: 2, offset: 1)
        let span = try #require(old.selection(from: start, to: .init(row: 2, offset: 3)))
        var spans = [span]
        for width in [4, 8] {
            try #require(session.resize(try liveSize(width, 3), preserving: &spans))
            #expect(session.document.page.retained.sharesStorage(with: old.page.retained))
            #expect(session.document.viewport == 1..<4)
            #expect(session.visible == ["D", "界e\u{301}", "F"])
            let paint = session.viewportBackgrounds
            #expect(paint.map(\.columns) == [1..<width, 3..<width, 1..<width])
            let blue = LiveColor.indexed(4)
            #expect(paint.map(\.color) == [blue, blue, blue])
            #expect(spans == [span])
            #expect(session.document.text(for: span)?.utf8.elementsEqual("e\u{301}".utf8) == true)
        }
        session.expectOutput("\r\nI")
        #expect(session.document.viewport == 0..<3)
        #expect(held.document.viewport == 1..<4 && held.export() == "C\nD\n界e\u{301}\nF\nG\nH\n")
    }

    @Test
    func narrowingToTheInsertionPointProjectsBothCursorsAndKeepsTheLastGlyph() throws {
        var session = try terminal(8, 2, showing: "A\r\nabcde\u{1b}7")
        var restored = session
        restored.expectOutput("\(csi)H")
        let narrow = try liveSize(5, 2)
        try #require(session.resize(narrow) == true)
        try #require(restored.resize(narrow) == true)
        var wider = session
        session.expectOutput("\u{301}X")
        #expect(session.export().utf8.elementsEqual("A\nabcde\u{301}X\n".utf8))
        #expect(session.historyCount == 1 && session.viewportJoins == [false, true])
        restored.expectOutput("\u{1b}8X", exports: "A\nabcdeX\n")
        #expect(restored.historyCount == 1)
        try #require(wider.resize(try liveSize(8, 2)))
        wider.expectOutput("X\u{1b}8Y", exports: "A\nabcdeY\n")
        #expect(wider.historyCount == 0)
    }

    @Test
    func alternateClippingEndsCompositionEvenAfterWideningAgain() throws {
        var session = try terminal(6, 1, showing: "\(csi)?1049habcd界\u{1b}7")
        try #require(session.resize(try liveSize(5, 1)))
        #expect(session.visible == ["abcd"])
        var clipped = session
        clipped.expectOutput("\u{301}", exports: "abcd界\n")
        var edited = session
        edited.expectOutput("X", exports: "abcdX\n")
        try #require(session.resize(try liveSize(6, 1)))
        session.expectOutput("\u{301}", exports: "abcd界\n")
        session.expectOutput("\u{1b}8X", exports: "abcdX\n")
        #expect(session.historyCount == 0)
    }

    @Test
    func fittingHistoryStillReturnsToUnusedScreenRows() throws {
        var session = try terminal(6, 3, showing: "A\r\nB\r\nC\r\nD\(csi)2J")
        session.scroll(by: 1)
        #expect(session.historyCount == 1 && session.scrolledBack == 1)
        try #require(session.resize(try liveSize(4, 3)))
        #expect(session.historyCount == 0 && session.scrolledBack == 0)
        #expect(session.visible == ["A", "", ""])
    }

    @Test
    func individuallyFittingHistoryFragmentsStillJoinAcrossTheSelection() throws {
        var session = try terminal(4, 2, showing: "abcdef\r\nY\r\nZ")
        let start = LivePosition(row: 0, offset: 3)
        let end = LivePosition(row: 1, offset: 1)
        let span = try #require(session.document.selection(from: start, to: end))
        var spans = [span]
        try #require(session.resize(try liveSize(6, 2), preserving: &spans))
        #expect(session.historyCount == 1)
        let kept = try #require(spans.first)
        #expect(kept.first == start && kept.last == LivePosition(row: 0, offset: 5))
        #expect(session.document.text(for: kept) == "de")
    }
}
