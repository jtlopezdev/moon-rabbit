// Copyright (c) 2027 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveGraphicsTests {
    private let esc = "\u{1b}"

    @Test
    func lineDrawingUsesOnlyTheInvokedSet() throws {
        let row = "\(esc)(0lqqk\(esc)(Bq\(esc))0q\u{e}\u{e}x\(esc)(Bq\u{f}\u{f}q"
        let bytes = Array(row.utf8)
        for cut in 0...bytes.count {
            var session = try terminal(12, 1)
            #expect(session.receive(bytes[..<cut]).isEmpty)
            #expect(session.receive(bytes[cut...]).isEmpty)
            session.expectOutput(
                "\(esc)[6n", effects: [.reply("\(esc)[1;10R")], exports: "┌──┐qq│─q\n")
        }
    }

    @Test
    func controlPicturesAndScanLinesEachOccupyOneColumn() throws {
        var session = try terminal(40, 1)
        let keys = "^_\u{60}abcdefghijklmnopqrstuvwxyz{|}~"
        for byte in ("\(esc)(0" + keys).utf8 {
            #expect(session.receive([byte]).isEmpty)
        }
        let symbols = "^ ◆▒␉␌␍␊°±␤␋" + "┘┐┌└┼⎺⎻─⎼⎽├┤┴┬│" + "≤≥π≠£·"
        #expect(session.export().utf8.elementsEqual((symbols + "\n").utf8))
        #expect(session.viewportContent[0].map(\.width) == Array(repeating: 1, count: 33))
    }

    @Test
    func anIncompleteDesignationCanBranchOrBeCancelled() throws {
        let prefix = try terminal(4, 1, showing: "\(esc)(")
        var line = prefix
        var plain = prefix
        var cancelled = prefix
        line.expectOutput("\u{7}0q", effects: [.bell], exports: "─\n")
        plain.expectOutput("Bq", exports: "q\n")
        cancelled.expectOutput("\u{18}0q", exports: "0q\n")
    }

    @Test
    func savedRenditionRestoresDesignationAndShiftAcrossPageSwitches() throws {
        var session = try terminal(8, 1)
        session.expectOutput("\(esc))0\u{e}\(esc)[31m\(esc)7")
        session.expectOutput("\(esc))B\(esc)(0\u{f}\(esc)[m\(esc)8x\u{f}x", exports: "│x\n")
        #expect(session.viewportContent[0].allSatisfy { $0.style.foreground == .indexed(1) })
        session.expectOutput("\(esc)[?1049h\(esc))B\u{e}q", exports: "q\n")
        session.expectOutput("\(esc)[?1049l\u{e}q", exports: "│x─\n")
        session.expectOutput("\(esc)cq\u{e}q", effects: [.reset], exports: "qq\n")
    }

    @Test
    func wrappedGraphicsKeepTheirSelectionAndTheOriginalLink() throws {
        var session = try terminal(4, 1, history: 2)
        session.expectOutput(
            "\(esc)(0\(esc)]8;;/q\u{7}qq界\(esc)[0mxq\(esc)]8;;\u{7}\(esc)(Bq",
            exports: "──界│─q\n")
        let original = session.document
        let start = LivePosition(row: 0, offset: 1)
        let span = try #require(original.selection(from: start, to: .init(row: 1, offset: 2)))
        var spans = [span]
        try #require(session.resize(try liveSize(7, 1), preserving: &spans))
        let selected = try #require(spans.first)
        #expect(selected.first == start && selected.last == LivePosition(row: 0, offset: 5))
        #expect(session.document.text(for: selected) == "─界│─")
        #expect(original.text(for: span) == "─界│─")
        let cells = session.viewportContent[0]
        #expect(cells.map(\.width) == [1, 1, 2, 0, 1, 1, 1])
        #expect(cells.prefix(6).allSatisfy { $0.style.hyperlink == "/q" })
        #expect(cells.last?.style.hyperlink == nil)
    }
}
