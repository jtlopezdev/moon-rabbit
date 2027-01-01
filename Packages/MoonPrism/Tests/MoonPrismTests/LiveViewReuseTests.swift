// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

@testable import MoonPrism

struct LiveViewReuseTests {
    @Test
    func documentReadsTheOriginalRowsWithoutHoldingTheDisplayCopy() throws {
        var session = try terminal(4, 1, showing: "abcdefgh\r\nX")
        session.scroll(by: .max)
        try #require(session.resize(try liveSize(8, 1)))
        let displayed = LiveRowGrid(cells: session.viewportContent[0])
        let document = session.document
        let frame = document.page.cells(padded: false)
        #expect(frame == session.viewportContent)
        #expect(!displayed.sharesLayout(with: LiveRowGrid(cells: frame[0])))
        #expect(displayed.sharesLayout(with: LiveRowGrid(cells: session.viewportContent[0])))
        session.clearHistory()
        #expect(document.viewportTextRows.map(\.text) == ["abcdefgh"])
        #expect(session.viewportContent[0].map(\.text) == ["X"])
    }

    @Test
    func unchangedJoinsFollowTheReaderWhenAnEarlierLineUnwraps() throws {
        let output = "1234567890\r\nabcd界ef\r\nqrstuvwx\r\nA\r\nB\r\nC\r\nD"
        var session = try terminal(4, 2, showing: output)
        try #require(session.resize(try liveSize(8, 2)))
        session.scroll(by: session.historyCount - 2)
        let saved = session
        let first = saved.viewportContent.map { LiveRowGrid(cells: $0) }
        let start = LivePosition(row: 2, offset: 3)
        let span = try #require(saved.document.selection(from: start, to: .init(row: 2, offset: 6)))
        var spans = [span]
        for (width, height, top) in [(9, 2, 2), (10, 3, 1), (12, 2, 1), (8, 3, 2)] {
            try #require(session.resize(try liveSize(width, height), preserving: &spans))
            #expect(session.document.viewport.lowerBound == top)
            let frame = session.viewportContent
            let expected = ["abcd界ef", "qrstuvwx", "A"].prefix(height)
            try #require(frame.map { $0.map(\.text).joined() } == Array(expected))
            for index in first.indices {
                #expect(first[index].sharesLayout(with: LiveRowGrid(cells: frame[index])))
            }
            let selected = try #require(spans.first)
            #expect(selected.first.row == top)
            #expect(session.document.text(for: selected) == "d界e")
        }
        #expect(saved.document.text(for: span) == "d界e")
    }

    @Test
    func equalLengthRowsWithEquivalentSpellingNeverExchangeOccurrences() throws {
        let decomposed = "ABCDe\u{301}fgh"
        let composed = "ABCDéfgh"
        let output = "123456789\r\n\(decomposed)\r\n\(composed)\r\nX\r\nY\r\nZ"
        var session = try terminal(4, 3, showing: output)
        try #require(session.resize(try liveSize(8, 3)))
        session.scroll(by: .max)
        let saved = session
        let start = LivePosition(row: 3, offset: 3)
        let span = try #require(saved.document.selection(from: start, to: .init(row: 3, offset: 6)))
        var spans = [span]
        try #require(session.resize(try liveSize(9, 3), preserving: &spans))
        let frame = session.viewportContent
        #expect(frame[1].map(\.text).joined().utf8.elementsEqual(decomposed.utf8))
        #expect(frame[2].map(\.text).joined().utf8.elementsEqual(composed.utf8))
        #expect(saved.viewportContent[2].map(\.text).joined().utf8.elementsEqual(decomposed.utf8))
        let selected = try #require(spans.first)
        #expect(selected.first == LivePosition(row: 2, offset: 3))
        #expect(session.document.text(for: selected)?.utf8.elementsEqual("Déf".utf8) == true)
    }

    @Test
    func movingAWideCutRefreshesOnlyTheChangedRows() throws {
        let output = "keep!\r\nabcd\u{1b}[31m界\u{1b}[0mef\r\nA\r\nB\r\nC"
        var session = try terminal(4, 3, showing: output)
        try #require(session.resize(try liveSize(8, 3)))
        session.scroll(by: .max)
        let saved = session
        let unchanged = LiveRowGrid(cells: saved.viewportContent[0])
        try #require(session.resize(try liveSize(5, 3)))
        let frame = session.viewportContent
        try #require(frame.map { $0.map(\.text).joined() } == ["keep!", "abcd", "界ef"])
        #expect(unchanged.sharesLayout(with: LiveRowGrid(cells: frame[0])))
        #expect(session.viewportJoins == [false, false, true])
        #expect(frame[2].map(\.width) == [2, 0, 1, 1])
        #expect(frame[2][1].style.foreground == .indexed(1))
        #expect(saved.visible == ["keep!", "abcd界ef", "A"])
    }

    @Test
    func alternatePageClipsAndRestoresItsOwnCells() throws {
        var session = try terminal(4, 2, showing: "abcdefgh\r\nX\r\nY")
        try #require(session.resize(try liveSize(8, 2)))
        session.scroll(by: .max)
        #expect(session.viewportContent[0].map(\.text).joined() == "abcdefgh")
        session.expectOutput("\u{1b}[?1049habcd界ef")
        for (width, expected) in [(5, "abcd"), (8, "abcd界ef")] {
            try #require(session.resize(try liveSize(width, 2)))
            #expect(session.viewportContent.map { $0.map(\.text).joined() } == [expected, ""])
        }
        session.expectOutput("\u{1b}[?1049l")
        #expect(session.viewportContent.map { $0.map(\.text).joined() } == ["X", "Y"])
        session.scroll(by: .max)
        #expect(session.viewportContent[0].map(\.text).joined() == "abcdefgh")
    }
}
