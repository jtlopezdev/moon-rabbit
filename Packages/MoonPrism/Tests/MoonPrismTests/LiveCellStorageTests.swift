// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

@testable import MoonPrism

struct LiveCellStorageTests {
    private let destination = "https://example.org/e\u{301};part"

    @Test
    func separateLinkCommandsCompareByDestinationAndKeepTheirSpelling() throws {
        var session = try terminal(8, 1, showing: "\u{1b}]8;id=a;\(destination)\u{7}x")
        session.expectOutput("x")
        let composed = "https://example.org/é;part"
        for byte in "\u{1b}]8;id=b;\(composed)\u{7}x".utf8 {
            #expect(session.receive([byte]).isEmpty)
        }
        session.expectOutput("\u{1b}]8;;/x\u{7}x\u{1b}]8;;\u{7}x")
        session.expectOutput("\u{1b}]8;;/x\u{7}\u{1b}]8;malformed\u{7}x", exports: "xxxxxx\n")
        let row = session.viewportContent[0]
        try #require(row.count == 6)
        #expect(row[0] == row[1] && row[1] == row[2])
        #expect(row[0].style.link === row[1].style.link)
        #expect(row[1].style.link !== row[2].style.link)
        #expect(row[0].style.hyperlink?.utf8.elementsEqual(destination.utf8) == true)
        #expect(row[2].style.hyperlink?.utf8.elementsEqual(composed.utf8) == true)
        #expect(row[3].style.hyperlink == "/x" && row[3] != row[2])
        #expect(row[4] == LiveCell(text: "x") && row[5] == row[4])
    }

    @Test
    func independentHistoryTransfersPreserveIdentityUntilAnEdit() throws {
        let record = String(repeating: "x", count: 64)
        let original = try terminal(64, 1, history: 8, showing: record)
        let start = LivePosition(row: 0, offset: 2)
        let span = try #require(
            original.document.selection(from: start, to: .init(row: 0, offset: 8)))
        var left = original
        var right = original
        left.expectOutput("\r\nL")
        right.expectOutput("\r\nR")
        #expect(left.document.rebased(span, from: original.document) == span)
        #expect(right.document.rebased(span, from: left.document) == span)
        var spans = [span]
        try #require(left.resize(try liveSize(64, 2), preserving: &spans))
        #expect(spans == [span])
        let restored = left.document
        left.expectOutput("\u{1b}[1;4Hx")
        #expect(left.document.rebased(span, from: restored) == nil)
        #expect(left.export() == record + "\nL\n")
        #expect(right.export() == record + "\nR\n")
        #expect(original.export() == record + "\n")
        #expect(restored.text(for: span) == "xxxxxx")
    }

    @Test
    func changingWidthOrLinkOnACopyLeavesTheOriginalStyleAlone() {
        var style = LiveStyle()
        style.hyperlink = destination
        let original = LiveCell(style: style)
        var copy = original
        for width in [0, 2, 1] {
            copy.width = width
            #expect(copy.width == width)
            #expect((copy == original) == (width == 1))
        }
        copy.style.hyperlink = ""
        #expect(copy.style.hyperlink == "" && copy != original)
        copy.style.hyperlink = nil
        #expect(copy == LiveCell())
        #expect(original.style.hyperlink == destination)
    }

    @Test
    func linkedGlyphsKeepBothColumnsThroughCutsAndAnEditToTheRestoredRow() throws {
        let open = "\u{1b}]8;;\(destination)\u{7}\u{1b}[1;31m"
        let close = "\u{1b}]8;;\u{7}\u{1b}[0m"
        let log = open + "abe\u{301}界!" + close + "\r\nX"
        var session = try terminal(3, 1, history: 4, showing: log)
        let start = LivePosition(row: 0, offset: 2)
        var spans = [
            try #require(session.document.selection(from: start, to: .init(row: 1, offset: 1)))
        ]
        let cells = linkedCells()
        for width in [6, 4, 6] {
            try #require(session.resize(try liveSize(width, 1), preserving: &spans))
            let doc = session.document
            let rows = try #require(doc.content(in: 0..<session.historyCount))
            #expect(rows.lines.map(\.count) == (width == 4 ? [3, 3] : [6]))
            #expect(rows.lines.flatMap { $0 } == cells)
            let text = try #require(spans.first.flatMap { doc.text(for: $0) })
            #expect(text.utf8.elementsEqual("e\u{301}界".utf8))
        }
        try #require(session.resize(try liveSize(6, 2), preserving: &spans))
        let snapshot = session
        session.expectOutput("\u{1b}[1;5HZ")
        let expected = Array(cells.prefix(3)) + [LiveCell(), LiveCell(text: "Z"), cells[5]]
        #expect(session.viewportContent[0] == expected)
        #expect(snapshot.viewportContent[0] == cells)
    }

    private func linkedCells() -> [LiveCell] {
        var style = LiveStyle()
        style.hyperlink = destination
        style.bold = true
        style.foreground = .indexed(1)
        return [
            LiveCell(text: "a", style: style), LiveCell(text: "b", style: style),
            LiveCell(text: "e\u{301}", style: style), LiveCell(text: "界", width: 2, style: style),
            LiveCell(width: 0, style: style), LiveCell(text: "!", style: style),
        ]
    }
}

extension LiveCellStorageTests {
    @Test
    func hyperlinkChangesAndUnderlineResetsStayIndependentAcrossEveryCut() throws {
        let open = "\u{1b}]8;;\(destination)\u{7}"
        let close = "\u{1b}]8;;\u{7}"
        let text = "\u{1b}[4ma\(open)b\u{1b}[24mc\u{1b}[4md\(close)e\(open)f\u{1b}[mg\(close)h"
        let bytes = Array(text.utf8)
        for cut in 0...bytes.count {
            var session = try terminal(8, 1)
            #expect(session.receive(bytes.prefix(cut)).isEmpty)
            #expect(session.receive(bytes.dropFirst(cut)).isEmpty)
            let row = session.viewportContent[0]
            try #require(row.map(\.text).joined() == "abcdefgh" && row.count == 8)
            let underlines = [true, true, false, true, true, true, false, false]
            #expect(row.map(\.style.underline) == underlines)
            let links = [
                nil, destination, destination, destination, nil, destination, destination, nil,
            ]
            #expect(row.map(\.style.hyperlink) == links)
            #expect(
                row[1].style.link === row[2].style.link && row[2].style.link === row[3].style.link)
            #expect(row[5].style.link === row[6].style.link)
            #expect(row[1].style.link !== row[5].style.link)
        }
    }

    @Test
    func editingAnUnderlinedLinkOnACopyPreservesTheOtherAttribute() {
        var style = LiveStyle()
        style.underline = true
        style.hyperlink = destination
        let original = style
        style.underline = false
        #expect(style.link === original.link && !style.underline)
        style.underline = true
        #expect(style == original)
        style.hyperlink = nil
        #expect(style.underline && style.hyperlink == nil)
        #expect(original.underline && original.hyperlink == destination)
        style.underline = false
        #expect(style == LiveStyle())
    }
}
