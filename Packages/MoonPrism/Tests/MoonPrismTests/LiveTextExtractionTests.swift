// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

@testable import MoonPrism

struct LiveTextExtractionTests {
    @Test(arguments: [8, 4])
    func nestedSlicesUseRowOffsetsAcrossOneOrTwoBuffers(columns: Int) throws {
        var session = try terminal(columns, 1, showing: "Xa界e\u{301} ZY\r\nQ")
        if columns == 4 {
            try #require(session.resize(try liveSize(8, 1)))
        }
        let row = try #require(session.document.page.retained.first)
        let middle = row.portion(1..<7)
        #expect(middle.cut(at: 2) == 1)
        // In the joined row the buffer boundary is now at column three.
        let slices = [
            (0..<0, ""), (0..<3, "a界"), (1..<4, "界e\u{301}"),
            (3..<6, "e\u{301} Z"), (4..<6, " Z"), (6..<6, ""),
        ]
        for (range, expected) in slices {
            let part = middle.portion(range)
            #expect(part.count == range.count)
            #expect(part.textRow(8).text.utf8.elementsEqual(expected.utf8))
        }
    }

    @Test
    func wrappedFragmentKeepsPrintedSpacesButTrimsClippedGaps() throws {
        let head = String(repeating: "P", count: 20)
        let glyph = "e" + String(repeating: "\u{301}", count: 8)
        let end = String(repeating: "z", count: 11) + " "
        let input = head + glyph + " \u{1b}[2C" + end + "\r\nX"
        var session = try terminal(40, 1, showing: input)
        let start = LivePosition(row: 0, offset: head.utf16.count - 1)
        let last = try #require(session.document.end(of: 0))
        let selection = try #require(session.document.selection(from: start, to: last))
        var spans = [selection]
        try #require(session.resize(try liveSize(20, 1), preserving: &spans))
        session.scroll(by: 1)
        let doc = session.document
        let fragment = try #require(doc.text(in: doc.viewport))
        let expected = glyph + "   " + end
        let selected = try #require(spans.first.flatMap { doc.text(for: $0) })
        #expect(selected.utf8.elementsEqual(("P" + expected).utf8))
        #expect(fragment.joins == [true])
        #expect(fragment.text.utf8.elementsEqual(expected.utf8))
        #expect(doc.viewportTextRows.first?.unused == 4)
        let clipped = doc.page.physicalRow(at: doc.viewport.lowerBound).textRow(4)
        #expect(clipped.text.utf8.elementsEqual((glyph + " ").utf8))
        #expect(clipped.unused == 2)
        #expect(session.export().utf8.elementsEqual((head + expected + "\nX\n").utf8))
    }

    @Test
    func joinedHistoryMasksWideTextAndPreservesLinksThroughClipping() throws {
        let head = String(repeating: "h", count: 32)
        let destination = "https://example.org/e\u{301}"
        let linked = "\u{1b}]8;;\(destination)\u{7}e\u{301}!\u{1b}[8m界\u{1b}[m\u{1b}]8;;\u{7}"
        let end = String(repeating: "Z", count: 26)
        var session = try terminal(32, 1, showing: head + linked + end + "\r\nX")
        try #require(session.resize(try liveSize(64, 1)))
        let doc = session.document
        let row = try #require(doc.page.retained.first)
        let prefix = head + "e\u{301}!"
        let clipped = row.textRow(35)
        #expect(clipped.text.utf8.elementsEqual(prefix.utf8))
        #expect(clipped.unused == 1)
        #expect(row.textRow(36).text.utf8.elementsEqual((prefix + "  ").utf8))
        let expected = prefix + "  " + end
        let text = try #require(doc.text(in: 0..<1))
        #expect(text.text.utf8.elementsEqual(expected.utf8))
        #expect(session.export().utf8.elementsEqual((expected + "\nX\n").utf8))
        let cells = try #require(doc.content(in: 0..<1)?.lines.first)
        try #require(cells.count == 62)
        #expect(cells[34].style.hyperlink?.utf8.elementsEqual(destination.utf8) == true)
        #expect(cells[36].style.hyperlink == nil)
    }
}
