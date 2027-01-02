// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveStyledExportTests {
    @Test
    func reflowPreservesBlankLinesAroundALinkWithTwoWideWraps() throws {
        let link = "\u{1b}]8;;/item\u{7}abe\u{301}\u{1b}[8m界!\u{1b}[28m😀 \u{1b}]8;;\u{7}"
        let input = "\r\n" + link + "\r\n\r\né\r\n"
        let expected = "\nabe\u{301}   😀 \n\né\n\n"
        var session = try terminal(4, 1, history: 8, showing: input)
        #expect(session.export().utf8.elementsEqual(expected.utf8))
        for (width, count) in [(9, 1), (5, 2), (4, 3)] {
            try #require(session.resize(try liveSize(width, 1)))
            #expect(session.export().utf8.elementsEqual(expected.utf8))
            let record = try #require(session.document.content(in: 1..<(1 + count)))
            #expect(record.joins == [false] + Array(repeating: true, count: count - 1))
            let cells = record.lines.flatMap { $0 }
            #expect(cells.allSatisfy { $0.style.hyperlink == "/item" })
            #expect(cells.filter { $0.style.concealed }.map(\.width) == [2, 0, 1])
        }
    }

    @Test
    func aFullBlockDistinguishesTheFinalNewlineFromHardAndSoftBreaks() throws {
        let fill = String(repeating: "x", count: 247)
        let prefixes = (1000..<1064).map { String($0) + fill }
        let input = prefixes.map { $0 + "\u{1b}[8m界\u{1b}[28mé" }.joined(separator: "\r\n")
        let expected = prefixes.map { $0 + "  é" }.joined(separator: "\n")
        var session = try terminal(255, 1, history: 127, showing: input)
        #expect(session.export().utf8.elementsEqual((expected + "\n").utf8))
        session.expectOutput("!")
        // The last row ends exactly at 16 KiB before the terminal newline.
        #expect(expected.utf8.count + 1 == 16_384)
        #expect(session.export().utf8.elementsEqual((expected + "!\n").utf8))
        var hard = session
        hard.expectOutput("\r\n" + input)
        let twoBlocks = expected + "!\n" + expected
        #expect(twoBlocks.utf8.count == 32_768)
        #expect(hard.export().utf8.elementsEqual((twoBlocks + "\n").utf8))
        try checkPhysicalRanges(hard.document, expected: twoBlocks)
        hard = session
        hard.expectOutput("\r\n😀")
        #expect(hard.export().utf8.elementsEqual((expected + "!\n😀\n").utf8))
        session.expectOutput("😀\r\n")
        #expect(session.export().utf8.elementsEqual((expected + "!😀\n\n").utf8))
        let physical = try #require(session.document.text(in: session.document.rows))
        #expect(physical.text.utf8.elementsEqual((expected + "!\n😀\n").utf8))
        #expect(physical.joins == Array(repeating: false, count: 64) + [true, false])
    }

    private func checkPhysicalRanges(_ document: LiveDocument, expected twoBlocks: String) throws {
        let blocks = try #require(document.text(in: document.rows))
        #expect(blocks.text.utf8.elementsEqual(twoBlocks.utf8))
        #expect(blocks.joins == Array(repeating: false, count: 128))
        let middle = try #require(document.text(in: 1..<127))
        let body = twoBlocks.split(separator: "\n").dropFirst().dropLast().joined(separator: "\n")
        #expect(middle.text.utf8.elementsEqual(body.utf8))
        #expect(middle.joins == Array(repeating: false, count: 126))
        let empty = try #require(document.text(in: 128..<128))
        #expect(empty.text.isEmpty && empty.joins.isEmpty)
    }

    @Test
    func combiningMarksCanTakeOneRowBeyondTheExportBuffer() throws {
        let glyph = "é" + String(repeating: "\u{301}", count: 63)
        let row = ">" + String(repeating: glyph, count: 128)
        #expect(row.utf8.count == 16_385)
        let session = try terminal(129, 1, history: 2, showing: "\u{1b}[3m" + row + "界\r\n")
        let rows = session.textRows()
        try #require(rows.count == 3)
        #expect(rows[0].text.utf8.elementsEqual(row.utf8))
        #expect(rows.suffix(2).map(\.text) == ["界", ""])
        #expect(rows.map(\.unused) == [0, 127, 129])
        #expect(rows.map(\.startsWide) == [false, true, false])
        #expect(rows.map(\.joined) == [false, true, false])
        #expect(session.export().utf8.elementsEqual((row + "界\n\n").utf8))
    }
}

extension LiveStyledExportTests {
    @Test(arguments: [1, 9, 77])
    func aPartialExportCanFinishInWrappedHistoryOrOnTheLivePage(height: Int) throws {
        // Each record exports 256 bytes before its separator. After the
        // first 64, the rest can be in history, span the boundary or be live.
        let fill = String(repeating: "x", count: 249)
        let rows = (100..<263).map { "\($0)" + fill + "e\u{301}" }
        let input = rows.map { $0 + "\u{1b}[8m!\u{1b}[m" }.joined(separator: "\r\n")
        let session = try terminal(256, height, history: 80 - height, showing: input)
        let retained = rows.suffix(80).map { $0 + " " }
        try #require(session.document.rows == 0..<80)
        let part = try #require(session.document.text(in: 3..<77))
        let expected = retained[3..<77].joined(separator: "\n")
        #expect(part.text.utf8.elementsEqual(expected.utf8))
        #expect(part.joins == Array(repeating: false, count: 74))
        let full = retained.joined(separator: "\n") + "\n"
        #expect(session.export().utf8.elementsEqual(full.utf8))
    }

    @Test
    func linkedPagesKeepEachDestinationAndExactSpellingWhileASelectionIsHeld() throws {
        let prefixes = ["0K", "1K", "2é", "3e\u{301}", "4A", "5B"]
        let records = prefixes.enumerated().map { index, prefix in
            let open = "\u{1b}]8;;/line/\(index)\u{7}"
            return open + "\(prefix)e\u{301}x\u{1b}[4m界\u{1b}[8my\u{1b}[mz\u{1b}]8;;\u{7}"
        }
        let text = prefixes.map { $0 + "e\u{301}x界 z" }
        let expected = text.joined(separator: "\n") + "\n"
        var session = try terminal(4, 2, history: 12, showing: records.joined(separator: "\r\n"))
        let end = LivePosition(row: 3, offset: 3)
        let span = try #require(session.document.selection(from: .init(row: 2, offset: 0), to: end))
        var spans = [span]
        try #require(session.resize(try liveSize(8, 2), preserving: &spans))
        #expect(session.export().utf8.elementsEqual(expected.utf8))
        session.scroll(by: .max)
        let held = session
        for top in [2, 0, 2, 0] {
            session.scroll(by: session.document.viewport.lowerBound - top)
            try checkLinkedPage(session, top: top, prefixes: prefixes)
            try checkLinkedPage(held, top: 0, prefixes: prefixes)
            try checkSelection(session.document, spans: spans, expected: text[1])
            #expect(session.export().utf8.elementsEqual(expected.utf8))
        }
        try #require(session.resize(try liveSize(4, 2), preserving: &spans))
        #expect(spans == [span])
    }

    private func checkSelection(
        _ document: LiveDocument, spans: [LiveSelection], expected: String
    ) throws {
        try #require(spans.count == 1)
        let selected = try #require(document.text(for: spans[0]))
        #expect(selected.utf8.elementsEqual(expected.utf8))
    }

    private func checkLinkedPage(_ session: LiveSession, top: Int, prefixes: [String]) throws {
        #expect(session.document.viewport == top..<(top + 2))
        let frame = session.viewportContent
        try #require(frame.count == 2)
        for (offset, cells) in frame.enumerated() {
            let row = top + offset
            let actual = cells.map(\.text).joined()
            let expected = prefixes[row] + "e\u{301}x界yz"
            #expect(actual.utf8.elementsEqual(expected.utf8))
            #expect(cells.map(\.width) == [1, 1, 1, 1, 2, 0, 1, 1])
            #expect(cells.allSatisfy { $0.style.hyperlink == "/line/\(row)" })
            #expect(cells.indices.filter { cells[$0].style.underline } == [4, 5, 6])
            #expect(cells.indices.filter { cells[$0].style.concealed } == [6])
        }
    }
}
