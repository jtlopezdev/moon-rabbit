// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveWideRowGrowthTests {
    @Test(arguments: [240, 1_000], [80, 96, 111])
    func splitRecordKeepsItsSelectionAcrossAHistoryWrap(columns: Int, cut: Int) throws {
        let head = ">" + String(repeating: "-", count: 91) + "LEFT"
        let tail = "right:0123456789"
        let bytes = Array((head + tail).utf8)
        var session = try terminal(columns, 1, history: 2)
        #expect(session.receive(bytes[..<1]).isEmpty)
        #expect(session.receive(bytes[1..<cut]).isEmpty)
        #expect(session.receive(bytes[cut...]).isEmpty)
        let old = session.document
        let start = LivePosition(row: 0, offset: 92)
        let span = try #require(old.selection(from: start, to: .init(row: 0, offset: 101)))
        session.expectOutput("\r\nX", exports: head + tail + "\nX\n")
        #expect(session.document.rebased(span, from: old) == span)
        var spans = [span]
        try #require(session.resize(try liveSize(96, 1), preserving: &spans))
        let moved = try #require(spans.first)
        #expect(moved.first == start && moved.last == LivePosition(row: 1, offset: 5))
        #expect(session.document.text(for: moved) == "LEFTright")
        #expect(session.document.text(in: 0..<2)?.text == head + "\n" + tail)
        try #require(session.resize(try liveSize(columns, 1), preserving: &spans))
        #expect(spans == [span])
        #expect(session.export() == head + tail + "\nX\n")
    }

    @Test(arguments: [240, 1_000])
    func sparseWideGlyphCanCombineAtTheMarginBeforeWrapping(columns: Int) throws {
        let prefix = String(repeating: "a", count: 160)
        var session = try terminal(columns, 1, history: 1, showing: prefix)
        let saved = session.document
        session.expectOutput("\u{1b}[\(columns - 1)G界")
        let marked = "界\u{301}"
        let line = prefix + String(repeating: " ", count: columns - 162) + marked
        session.expectOutput("\u{301}", exports: line + "\n")
        let row = session.viewportContent[0]
        #expect(row.suffix(2).map(\.width) == [2, 0])
        #expect(row.dropLast(2).last?.text == "")
        #expect(session.historyCount == 0)
        session.expectOutput("!", exports: line + "!\n")
        #expect(session.historyCount == 1 && session.viewportJoins == [true])
        #expect(saved.text(in: 0..<1)?.text == prefix)
    }

    @Test(arguments: [240, 1_000])
    func sparseWriteAndTailEditLeaveTheEarlierSnapshotIntact(columns: Int) throws {
        let body = String(repeating: "a", count: 151)
        var session = try terminal(columns, 1, showing: ">")
        session.expectOutput(body)
        session.expectOutput("1234567 ")
        let old = session.document
        let gap = String(repeating: " ", count: columns - 162)
        session.expectOutput(
            "\u{1b}[\(columns - 1)G!!", exports: ">" + body + "1234567 " + gap + "!!\n")
        let extended = session.document
        let row = session.viewportContent[0]
        try #require(row.count == columns)
        #expect(row[159].text == " " && row[160].text.isEmpty)
        let start = LivePosition(row: 0, offset: 156)
        let span = try #require(extended.selection(from: start, to: .init(row: 0, offset: 160)))
        session.expectOutput("\u{1b}[157GEDIT", exports: ">" + body + "1234EDIT" + gap + "!!\n")
        #expect(session.document.rebased(span, from: extended) == nil)
        #expect(extended.text(for: span) == "567 ")
        #expect(old.text(in: 0..<1)?.text == ">" + body + "1234567 ")
    }
}
