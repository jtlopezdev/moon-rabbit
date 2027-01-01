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
        hard = session
        hard.expectOutput("\r\n😀")
        #expect(hard.export().utf8.elementsEqual((expected + "!\n😀\n").utf8))
        session.expectOutput("😀\r\n")
        #expect(session.export().utf8.elementsEqual((expected + "!😀\n\n").utf8))
    }

    @Test
    func combiningMarksCanTakeOneRowBeyondTheExportBuffer() throws {
        let glyph = "é" + String(repeating: "\u{301}", count: 63)
        let row = ">" + String(repeating: glyph, count: 128)
        #expect(row.utf8.count == 16_385)
        let session = try terminal(129, 1, history: 2, showing: "\u{1b}[3m" + row + "界\r\n")
        #expect(session.textRows().map(\.joined) == [false, true, false])
        #expect(session.export().utf8.elementsEqual((row + "界\n\n").utf8))
    }
}
