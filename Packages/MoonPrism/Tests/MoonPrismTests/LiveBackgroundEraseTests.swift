// Copyright (c) 2027 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveBackgroundEraseTests {
    private let csi = "\u{1b}["
    private let blue = LiveColor.indexed(4)

    @Test
    func erasedSuffixPaintsTheMarginWithoutAddingTextOrAttributes() throws {
        let styled = "\u{1b}]8;;/link\u{7}\(csi)1;3;4;7;8;31;44m"
        let bytes = Array(("ABCDE\r" + styled + "X\(csi)\u{7}K").utf8)
        let empty = LiveStyle()
        for cut in 0...bytes.count {
            var session = try terminal(8, 1)
            let effects = session.receive(bytes[..<cut]) + session.receive(bytes[cut...])
            #expect(effects == [.bell])
            session.expectOutput("\(csi)6n", effects: [.reply(csi + "1;2R")], exports: " \n")
            let cells = session.viewport()[0]
            #expect(cells[0].style.hyperlink == "/link")
            #expect(cells[0].style.inverse && cells[0].style.concealed)
            for cell in cells.dropFirst() {
                #expect(cell.text.isEmpty && cell.width == 1)
                #expect(cell.style.background == blue)
                #expect(cell.style.foreground == nil && cell.style.hyperlink == nil)
                #expect(!cell.style.concealed && !cell.style.inverse)
                #expect(!cell.style.bold && !cell.style.italic && !cell.style.underline)
            }
            #expect(session.textRows().first?.unused == 7)
            session.expectOutput("\(csi)49m\(csi)K")
            #expect(session.viewport()[0].dropFirst().allSatisfy { $0.style == empty })
        }
    }

    @Test
    func displayAndLineErasesIncludeTheCursorAndStopAtTheirBoundaries() throws {
        let parent = try terminal(4, 3, showing: "abcd\r\nefgh\r\nijkl\(csi)2;2H\(csi)48;5;201m")
        let cases = [
            ("K", 5..<8, "abcd\ne\nijkl\n"), ("1K", 4..<6, "abcd\n  gh\nijkl\n"),
            ("2K", 4..<8, "abcd\n\nijkl\n"), ("J", 5..<12, "abcd\ne\n\n"),
            ("1J", 0..<6, "\n  gh\nijkl\n"), ("2J", 0..<12, "\n\n\n"),
            ("3J", 0..<0, "abcd\nefgh\nijkl\n"), ("9K", 0..<0, "abcd\nefgh\nijkl\n"),
        ]
        for (code, erased, expected) in cases {
            var session = parent
            session.expectOutput(
                "\(csi)\(code)\(csi)6n", effects: [.reply(csi + "2;2R")], exports: expected)
            let colors = session.viewport().flatMap { $0.map(\.style.background) }
            let ink = LiveColor.indexed(201)
            #expect(colors == (0..<12).map { erased.contains($0) ? ink : nil }, "\(code)")
        }
        #expect(parent.export() == "abcd\nefgh\nijkl\n")
    }

    @Test(arguments: [2, 3])
    func erasingEitherHalfReplacesOneWideGlyphWithTwoBlankCells(column: Int) throws {
        var session = try terminal(6, 1, showing: "A界Z")
        let rgb = LiveColor.rgb(11, 22, 33)
        session.expectOutput("\(csi)\(column)G\(csi)48;2;11;22;33m\(csi)X", exports: "A  Z\n")
        let row = session.viewport()[0]
        #expect(row.map(\.style.background) == [nil, rgb, rgb, nil, nil, nil])
        #expect(row.allSatisfy { $0.width == 1 })
        #expect(row.map(\.text) == ["A", "", "", "Z", "", ""])
    }

    @Test
    func paintingOverTheMarginSplitsRunsAndWritingPastAGapMakesItSelectable() throws {
        var session = try terminal(8, 1, showing: "AB\(csi)44m\(csi)K")
        let original = session
        let green = LiveColor.indexed(2)
        session.expectOutput("\(csi)5G\(csi)42m\(csi)2X\(csi)6G\(csi)m\(csi)X", exports: "AB\n")
        let runs = session.viewportBackgrounds
        #expect(runs.map(\.columns) == [2..<4, 4..<5, 6..<8])
        #expect(runs.map(\.color) == [blue, green, blue])
        #expect(session.document.end(of: 0) == LivePosition(row: 0, offset: 2))

        session.expectOutput("\(csi)4GX", exports: "AB X\n")
        #expect(session.viewportBackgrounds.map(\.columns) == [4..<5, 6..<8])
        let colors = session.viewport()[0].map(\.style.background)
        #expect(colors == [nil, nil, blue, nil, green, nil, blue, blue])
        let doc = session.document
        let first = LivePosition(row: 0, offset: 2)
        let gap = try #require(doc.selection(from: first, to: .init(row: 0, offset: 3)))
        #expect(doc.text(for: gap) == " ")
        #expect(original.export() == "AB\n")
        #expect(original.viewportBackgrounds.map(\.columns) == [2..<8])
    }

    @Test
    func scrollingProjectsOnlyTheVisibleBackgroundsAtViewportRows() throws {
        var session = try terminal(6, 2, history: 1, showing: "A\r\nBC\(csi)44m\(csi)K")
        #expect(session.viewportBackgrounds.map(\.row) == [1])
        session.expectOutput("\(csi)m\r\nDEF", exports: "A\nBC\nDEF\n")
        #expect(session.viewportBackgrounds.map(\.row) == [0])
        session.scroll(by: 1)
        #expect(session.viewportBackgrounds.map(\.row) == [1])
        session.scroll(by: -1)
        session.expectOutput("\r\nG", exports: "BC\nDEF\nG\n")
        #expect(session.viewportBackgrounds.isEmpty)
        session.scroll(by: .max)
        let run = try #require(session.viewportBackgrounds.first)
        #expect(run.row == 0 && run.columns == 2..<6 && run.color == blue)
        #expect(
            session.viewport()[0].map(\.style.background) == [nil, nil, blue, blue, blue, blue])
    }

    @Test
    func clippedAlternateBackgroundsStayOffTheNormalPageAndOutOfTheReading() throws {
        var session = try terminal(8, 1, showing: "A\(csi)44m\(csi)K")
        session.expectOutput("\(csi)?1049hXY\(csi)42m\(csi)65535X", exports: "XY\n")
        try #require(session.resize(try liveSize(4, 1)))
        let run = try #require(session.viewportBackgrounds.first)
        #expect(run.columns == 2..<4 && run.color == .indexed(2))
        #expect(session.viewportContent[0].map(\.text) == ["X", "Y"])
        guard case .retained(let reading) = session.captureViewport(byteLimit: 2) else {
            Issue.record("Two printed bytes should fit exactly")
            return
        }
        #expect(reading.text == "XY")
        session.expectOutput("\(csi)?1049l", exports: "A\n")
        #expect(session.viewport()[0].map(\.style.background) == [nil, blue, blue, blue])
        session.expectOutput("\u{1b}c", effects: [.reset], exports: "")
        #expect(session.viewportBackgrounds.isEmpty)
    }

    @Test
    func clippedInteriorColorsBecomeMarginsOnlyWhileTheFollowingGlyphIsHidden() throws {
        let line = "\(csi)?1049hA1234567Z\(csi)2G\(csi)44m\(csi)7X"
        var session = try terminal(9, 1, showing: line)
        #expect(session.viewportBackgrounds.isEmpty)
        try #require(session.resize(try liveSize(6, 1)))
        #expect(session.viewportBackgrounds.map(\.columns) == [1..<6])
        #expect(session.document.end(of: 0) == LivePosition(row: 0, offset: 1))
        try #require(session.resize(try liveSize(9, 1)))
        #expect(session.viewportBackgrounds.isEmpty)
        #expect(session.export() == "A       Z\n")
    }

    @Test
    func reflowKeepsInteriorGapsAndPrintedSpacesWithoutSelectingErasedPadding() throws {
        let text = "ab界e\u{301}XY! "
        var session = try terminal(10, 1, history: 8, showing: text)
        let spelling = "界e\u{301}  ! "
        let erase = "\(csi)6G\(csi)44m\(csi)2X\(csi)10G\(csi)K"
        session.expectOutput(erase + "\(csi)m\r\nZ", exports: "ab\(spelling)\nZ\n")
        let from = LivePosition(row: 0, offset: 2)
        let to = LivePosition(row: 0, offset: 9)
        let original = try #require(session.document.selection(from: from, to: to))
        var ranges = [original]
        try #require(session.resize(try liveSize(4, 1), preserving: &ranges))
        let doc = session.document
        let moved = try #require(ranges.first)
        #expect(moved.first == from && moved.last == LivePosition(row: 2, offset: 1))
        let copied = try #require(doc.text(for: moved))
        #expect(copied.utf8.elementsEqual(spelling.utf8))
        #expect(doc.text(in: doc.rows)?.text == "ab界\ne\u{301}  !\n \nZ")
        let middle = try #require(doc.content(in: 1..<2)?.lines.first)
        #expect(middle.map(\.style.background) == [nil, blue, blue, nil])
        try #require(session.resize(try liveSize(10, 1), preserving: &ranges))
        #expect(ranges == [original])
        #expect(session.export().utf8.elementsEqual("ab\(spelling)\nZ\n".utf8))
    }
}
