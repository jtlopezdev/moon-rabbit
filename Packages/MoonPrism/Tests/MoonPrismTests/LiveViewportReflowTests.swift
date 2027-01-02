// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveViewportReflowTests {
    private let labels = Array("ABCDEFGHIJKL")
    private let tail = "界e\u{301}!"
    private let selectionText = "H界e\u{301}!\nID:I界e\u{301}"

    private func records() throws -> LiveSession {
        // Identical second halves have distinct links, including the wide continuation.
        let lines = labels.map { "\u{1b}]8;;/\($0)\u{7}ID:\($0)\(tail)\u{1b}]8;;\u{7}" }
        return try terminal(4, 4, history: 20, showing: lines.joined(separator: "\r\n"))
    }

    private func expectFrame(
        _ session: LiveSession, top: Int, sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let split = session.columns == 4
        let expected = labels.flatMap { split ? ["ID:\($0)", tail] : ["ID:\($0)" + tail] }
        let range = top..<(top + 4)
        let document = session.document
        let sample = try #require(document.content(in: range), sourceLocation: sourceLocation)
        let frame = session.viewportContent
        #expect(document.viewport == range, sourceLocation: sourceLocation)
        try #require(frame == sample.lines, sourceLocation: sourceLocation)
        #expect(session.viewportContent == frame, sourceLocation: sourceLocation)
        let joins = range.map { split && !$0.isMultiple(of: 2) }
        #expect(session.viewportJoins == joins, sourceLocation: sourceLocation)
        try expectText(document, expected[range], joins, sourceLocation: sourceLocation)
        for (index, cells) in zip(range, frame) {
            let link = "/\(labels[split ? index / 2 : index])"
            let text = cells.map(\.text).joined()
            #expect(text.utf8.elementsEqual(expected[index].utf8), sourceLocation: sourceLocation)
            #expect(cells.allSatisfy { $0.style.hyperlink == link }, sourceLocation: sourceLocation)
        }
    }

    private func expectText(
        _ document: LiveDocument, _ expected: ArraySlice<String>, _ joins: [Bool],
        sourceLocation: SourceLocation
    ) throws {
        let reading = try #require(
            document.text(in: expected.indices), sourceLocation: sourceLocation)
        let body = expected.joined(separator: "\n")
        #expect(reading.text.utf8.elementsEqual(body.utf8), sourceLocation: sourceLocation)
        #expect(reading.joins == joins, sourceLocation: sourceLocation)
        let rows = document.viewportTextRows
        #expect(rows.map(\.joined) == joins, sourceLocation: sourceLocation)
        // Each wrapped suffix in this fixture starts with 界.
        #expect(rows.map(\.startsWide) == joins, sourceLocation: sourceLocation)
        #expect(rows.allSatisfy { $0.unused == 0 }, sourceLocation: sourceLocation)
        for (row, text) in zip(rows, expected) {
            #expect(row.text.utf8.elementsEqual(text.utf8), sourceLocation: sourceLocation)
        }
    }

    @Test
    func narrowingWhileAlternateIsActiveReflowsOnlyTheMainHistory() throws {
        var session = try terminal(4, 3, showing: "A界B\r\nC\r\nD\r\nE")
        session.expectOutput("\u{1b}[?1049hA界B")
        try #require(session.resize(try liveSize(2, 3)))
        #expect(session.document.text(in: 0..<1)?.text == "A")
        #expect(session.historyCount == 0)
        session.expectOutput("\u{1b}[?1049l")
        session.scroll(by: .max)
        try #require(session.viewportContent.map { $0.map(\.text).joined() } == ["A", "界", "B"])
        #expect(session.viewportContent[1].map(\.width) == [2, 0])
        #expect(session.viewportJoins == [false, true, true])
        #expect(session.document.text(in: 0..<3)?.text == "A\n界\nB")
    }

    @Test
    func overlappingAndPageScrollsKeepRejoinedHistorySeparateFromLiveEdits() throws {
        var session = try records()
        try #require(session.resize(try liveSize(8, 4)))
        let original = session.document
        let start = LivePosition(row: 7, offset: 3)
        let span = try #require(original.selection(from: start, to: .init(row: 8, offset: 7)))
        let steps = [
            (Int.max, 0), (-1, 1), (-2, 3), (2, 1), (-4, 5), (-2, 7),
            (1, 6), (4, 2), (Int.max, 0), (Int.min, 8), (1, 7),
        ]
        for (delta, top) in steps {
            session.scroll(by: delta)
            try expectFrame(session, top: top)
            #expect(session.document.rebased(span, from: original) == span)
        }
        let held = session.viewportContent
        session.expectOutput("\u{1b}[HX")
        #expect(session.document.rebased(span, from: original) == nil)
        #expect(session.viewportContent[1].map(\.text).joined() == "XD:I" + tail)
        session.scroll(by: 1)
        #expect(session.viewportContent[2].map(\.text).joined() == "XD:I" + tail)
        #expect(held[1].map(\.text).joined() == "ID:I" + tail)
        #expect(original.text(for: span) == selectionText)
    }

    @Test
    func onlyActualScrollsResetTheReaderColumnAcrossRepeatedReflow() throws {
        var session = try records()
        session.scroll(by: 9)
        try expectFrame(session, top: 11)
        let saved = session
        let start = LivePosition(row: 14, offset: 3)
        let end = LivePosition(row: 17, offset: 3)
        let span = try #require(saved.document.selection(from: start, to: end))
        var spans = [span]
        // Start on the second half of F. Moving away and back selects its first half.
        for (delta, top) in [(0, 11), (-1, 12), (1, 10), (-2, 14)] {
            try #require(session.resize(try liveSize(8, 4), preserving: &spans))
            session.scroll(by: delta)
            try expectFrame(session, top: top / 2)
            let selected = try #require(spans.first)
            #expect(selected.first == LivePosition(row: 7, offset: 3))
            #expect(selected.last == LivePosition(row: 8, offset: 7))
            let text = try #require(session.document.text(for: selected))
            #expect(text.utf8.elementsEqual(selectionText.utf8))
            try #require(session.resize(saved.size, preserving: &spans))
            try expectFrame(session, top: top)
            #expect(spans == [span])
        }
        try expectFrame(saved, top: 11)
    }
}

extension LiveViewportReflowTests {
    @Test
    func jumpsAndHeldStepsKeepBothSidesOfAnInteriorWrap() throws {
        let accent = "e" + String(repeating: "\u{301}", count: 9)
        let middle = accent + "a界xy"
        let linked = "\u{1b}]8;;/wide\u{7}界\u{1b}]8;;\u{7}"
        let text = "012345\u{1b}[4m\(accent)a\(linked)\u{1b}[mxy6789\r\nabcdefghijklmnop\r\nQ\r\nR"
        var session = try terminal(8, 2, showing: text)
        let start = LivePosition(row: 0, offset: 6)
        let span = try #require(
            session.document.selection(from: start, to: .init(row: 1, offset: 3)))
        var spans = [span]
        // At six columns the middle row needs the last two cells of one
        // original row and the first four of the next. Neither slice is whole.
        try #require(session.resize(try liveSize(6, 2), preserving: &spans))
        session.scroll(by: .max)
        let held = session
        expectMiddle(held, at: 1, text: middle)
        session.scroll(by: -3)
        #expect(session.viewportContent.map { $0.map(\.text).joined() } == ["abcdef", "ghijkl"])
        session.scroll(by: 1)
        let previous = session
        session.scroll(by: 1)
        #expect(previous.viewportContent.map { $0.map(\.text).joined() } == ["6789", "abcdef"])
        expectMiddle(session, at: 0, text: middle)
        let selected = try #require(spans.first.flatMap { session.document.text(for: $0) })
        #expect(selected.utf8.elementsEqual(middle.utf8))
        try #require(session.resize(try liveSize(8, 2), preserving: &spans))
        #expect(spans == [span])
        expectMiddle(held, at: 1, text: middle)
    }

    private func expectMiddle(
        _ session: LiveSession, at index: Int, text: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let cells = session.viewportContent[index]
        let links = [nil, nil, "/wide", "/wide", nil, nil]
        let underlines = [true, true, true, true, false, false]
        let actual = cells.map(\.text).joined()
        #expect(actual.utf8.elementsEqual(text.utf8), sourceLocation: sourceLocation)
        #expect(cells.map(\.width) == [1, 1, 2, 0, 1, 1], sourceLocation: sourceLocation)
        #expect(cells.map(\.style.hyperlink) == links, sourceLocation: sourceLocation)
        #expect(cells.map(\.style.underline) == underlines, sourceLocation: sourceLocation)
        #expect(session.viewportJoins[index], sourceLocation: sourceLocation)
    }
}
