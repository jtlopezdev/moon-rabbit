// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

@testable import MoonPrism

struct LiveHistoryViewTests {
    // The only wide glyph in these transcripts is a red 界. Check both
    // columns independently of the document's own row projection.
    private func cells(_ text: String) -> [LiveCell] {
        var red = LiveStyle()
        red.foreground = .indexed(1)
        return text.flatMap { glyph in
            if glyph == "界" {
                return [LiveCell(text: "界", width: 2, style: red), LiveCell(width: 0, style: red)]
            }
            return [LiveCell(text: String(glyph))]
        }
    }

    private func expectView(
        _ session: LiveSession, _ rows: [String], sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let doc = session.document
        let sample = try #require(doc.content(in: doc.viewport), sourceLocation: sourceLocation)
        let frame = session.viewportContent
        let expected = rows.map(cells)
        try #require(frame == expected, sourceLocation: sourceLocation)
        #expect(frame == sample.lines, sourceLocation: sourceLocation)
        #expect(session.viewportJoins == sample.joins, sourceLocation: sourceLocation)
        let padded = expected.map {
            $0 + Array(repeating: LiveCell(), count: session.columns - $0.count)
        }
        #expect(session.viewport() == padded, sourceLocation: sourceLocation)
    }

    @Test
    func overlappingScrollsReuseJoinedRowsWithoutChangingSelectionBuffers() throws {
        let output = "abcd\r\nWXYZ\u{1b}[31m界\u{1b}[0me\u{301}f\r\nijklmnop\r\nQ\r\nR"
        var session = try terminal(4, 2, showing: output)
        try #require(session.resize(try liveSize(8, 2)))
        let original = session.document
        let start = LivePosition(row: 1, offset: 3)
        let span = try #require(original.selection(from: start, to: .init(row: 1, offset: 7)))
        session.scroll(by: .max)
        let saved = session
        let joined = "WXYZ界e\u{301}f"
        try expectView(session, ["abcd", joined])
        var copy = session.viewportContent
        let displayed = LiveRowGrid(cells: copy[1])
        copy[1][4].text = "!"
        #expect(copy[1][4].text == "!")
        for (step, row) in [(0, 1), (-1, 0), (1, 1)] {
            session.scroll(by: step)
            try expectView(session, row == 0 ? [joined, "ijklmnop"] : ["abcd", joined])
            let visible = session.viewportContent[row]
            #expect(visible.map(\.text).joined().utf8.elementsEqual(joined.utf8))
            let repeated = LiveRowGrid(cells: visible)
            #expect(displayed.sharesLayout(with: repeated))
            #expect(session.document.rebased(span, from: original) == span)
            #expect(session.document.text(for: span)?.utf8.elementsEqual("Z界e\u{301}".utf8) == true)
        }
        try expectView(saved, ["abcd", joined])
    }

    @Test
    func liveEditsStayVisibleAsHistoryGrowsBeneathAReader() throws {
        var session = try terminal(4, 3, history: 5, showing: "A\r\nB\r\nC\r\nD")
        session.scroll(by: 1)
        let saved = session
        session.expectOutput("\u{1b}[1;1HX\u{1b}[2;1HY")
        try expectView(session, ["A", "X", "Y"])
        session.expectOutput("\u{1b}[3;1H\r\nE")
        #expect(session.scrolledBack == 2)
        try expectView(session, ["A", "X", "Y"])
        session.expectOutput("\u{1b}[1;1HZ")
        try expectView(session, ["A", "X", "Z"])
        session.expectOutput("\u{1b}[3;1H\r\nF")
        #expect(session.scrolledBack == 3)
        try expectView(session, ["A", "X", "Z"])
        session.scroll(by: -2)
        try expectView(session, ["Z", "D", "E"])
        try expectView(saved, ["A", "B", "C"])
    }

    @Test
    func evictionDropsOnlyTheReaderRowsThatActuallyLeftHistory() throws {
        let output = "A\r\nB\r\nC\r\nD\r\nE\r\nF\r\nG\r\nH"
        var session = try terminal(4, 3, history: 5, showing: output)
        session.scroll(by: 3)
        let saved = session
        try expectView(session, ["C", "D", "E"])
        session.expectOutput("\r\nI")
        #expect(session.document.viewport == 1..<4)
        try expectView(session, ["C", "D", "E"])
        session.expectOutput("\u{1b}[3S")
        #expect(session.document.viewport == 0..<3)
        try expectView(session, ["E", "F", "G"])
        session.expectOutput("\u{1b}[3S")
        try expectView(session, ["H", "I", ""])
        try expectView(saved, ["C", "D", "E"])
    }

    @Test
    func scrollingMoreThanTheLimitReplacesTheWholeHistoryPrefix() throws {
        var session = try terminal(4, 4, history: 1, showing: "A\r\nB\r\nC\r\nD\r\nE")
        session.scroll(by: .max)
        try expectView(session, ["A", "B", "C", "D"])
        session.expectOutput("\u{1b}[3S")
        try expectView(session, ["D", "E", "", ""])
        session.scroll(by: .min)
        try expectView(session, ["E", "", "", ""])
    }
}

extension LiveHistoryViewTests {
    @Test
    func shrinkingPastTheReaderThenRestoringRowsKeepsEditsVisible() throws {
        var session = try terminal(4, 4, history: 3, showing: "A\r\nB\r\nC\r\nD\r\nE\r\nF\r\nG")
        session.scroll(by: 2)
        let before = session
        try expectView(session, ["B", "C", "D", "E"])
        try #require(session.resize(try liveSize(4, 2)))
        try expectView(session, ["C", "D"])
        try #require(session.resize(try liveSize(4, 3)))
        try expectView(session, ["C", "D", "E"])
        session.expectOutput("\u{1b}[HX")
        try expectView(session, ["C", "D", "X"])
        try #require(session.resize(try liveSize(4, 6)))
        #expect(session.scrolledBack == 0)
        try expectView(session, ["C", "D", "X", "F", "G", ""])
        try expectView(before, ["B", "C", "D", "E"])
    }

    @Test
    func resizingRebuildsTheVisiblePrefixAndRestoresRowsToTheLiveScreen() throws {
        var session = try terminal(4, 2, showing: "abcdefgh\r\nijklmnop\r\nQ\r\nR")
        session.scroll(by: .max)
        try expectView(session, ["abcd", "efgh"])
        let start = LivePosition(row: 0, offset: 2)
        let selected = try #require(
            session.document.selection(from: start, to: .init(row: 1, offset: 1)))
        var spans = [selected]
        try #require(session.resize(try liveSize(8, 2), preserving: &spans))
        try expectView(session, ["abcdefgh", "ijklmnop"])
        session.scroll(by: -1)
        try expectView(session, ["ijklmnop", "Q"])
        try #require(session.resize(try liveSize(8, 3), preserving: &spans))
        #expect(session.scrolledBack == 0)
        try expectView(session, ["ijklmnop", "Q", "R"])
        session.scroll(by: .max)
        try expectView(session, ["abcdefgh", "ijklmnop", "Q"])
        try #require(session.resize(try liveSize(8, 1), preserving: &spans))
        try expectView(session, ["abcdefgh"])
        try #require(session.resize(try liveSize(4, 3), preserving: &spans))
        try expectView(session, ["abcd", "efgh", "ijkl"])
        #expect(spans == [selected])
        #expect(session.document.text(for: selected) == "cde")
    }

    @Test
    func heightOnlyChangesReuseTheSurvivingHistoryPrefix() throws {
        var session = try terminal(4, 2, showing: "abcdefgh\r\nijklmnop\r\nQ\r\nR")
        session.scroll(by: .max)
        try #require(session.resize(try liveSize(8, 2)))
        let first = LiveRowGrid(cells: session.viewportContent[0])
        for height in [1, 2, 3, 1] {
            try #require(session.resize(try liveSize(8, height)))
            try expectView(session, Array(["abcdefgh", "ijklmnop", "Q"].prefix(height)))
            #expect(first.sharesLayout(with: LiveRowGrid(cells: session.viewportContent[0])))
        }
    }

    @Test
    func leavingTheReaderReleasesTheOldViewAcrossPageChangesAndClear() throws {
        var session = try terminal(6, 2, showing: "first\r\nsecond\r\nthird\r\nlast")
        session.scroll(by: .max)
        try expectView(session, ["first", "second"])
        session.expectOutput("\u{1b}[?1049halt")
        try expectView(session, ["alt", ""])
        session.expectOutput("\u{1b}[?1049l")
        try expectView(session, ["third", "last"])
        session.scroll(by: 1)
        try expectView(session, ["second", "third"])
        session.clearHistory()
        try expectView(session, ["third", "last"])
        session.expectOutput("\r\nnew")
        session.scroll(by: 1)
        try expectView(session, ["third", "last"])
        #expect(session.input([65]) == .input([65]))
        try expectView(session, ["last", "new"])
    }
}

extension LiveHistoryViewTests {
    @Test
    func singleStepsAcrossTheLiveBoundaryKeepPaintAndHeldFramesSeparate() throws {
        let csi = "\u{1b}["
        let labels = ["A", "B", "C", "D", "E", "F", "G", "H", "I"]
        let painted = labels.enumerated().map { index, text in
            text + "\(csi)48;5;\(index)m\(csi)K\(csi)m"
        }
        var session = try terminal(6, 4, history: 5, showing: painted.joined(separator: "\r\n"))
        let doc = session.document
        let start = LivePosition(row: 2, offset: 0)
        let span = try #require(doc.selection(from: start, to: .init(row: 4, offset: 1)))
        session.scroll(by: 2)
        let held = session
        session.expectOutput("\(csi)HX")
        let edited = ["A", "B", "C", "D", "E", "X", "G", "H", "I"]
        for depth in [3, 4, 5, 4, 3, 2, 1, 0, 1, 2] {
            let frame = session.viewportContent
            let previous = session
            session.scroll(by: depth - session.scrolledBack)
            expectPaintedView(session, edited[(5 - depth)..<(9 - depth)])
            #expect(session.document.rebased(span, from: doc) == span)
            #expect(session.document.text(for: span) == "C\nD\nE")
            #expect(previous.viewportContent == frame)
        }
        expectPaintedView(held, labels[3..<7])
    }

    private func expectPaintedView(_ session: LiveSession, _ expected: ArraySlice<String>) {
        let labels = session.viewportContent.map { $0.map(\.text).joined() }
        let runs = session.viewportBackgrounds
        #expect(labels == Array(expected))
        #expect(session.document.viewport == expected.indices)
        #expect(runs.map(\.row) == [0, 1, 2, 3])
        #expect(runs.map(\.color) == expected.indices.map { LiveColor.indexed(UInt8($0)) })
        #expect(runs.allSatisfy { $0.columns == 1..<6 })
    }
}
