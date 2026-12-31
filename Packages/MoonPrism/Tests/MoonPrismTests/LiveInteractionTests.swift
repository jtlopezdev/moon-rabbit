// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveInteractionTests {

    @Test(arguments: [1000, 1002, 1003])
    func wheelUsesTheTrackingModesCurrentEncoding(_ tracking: Int) throws {
        var child = try terminal(10, 2, showing: "\u{1b}[?\(tracking)h")
        let legacy: [UInt8] = [27, 91, 77, 96, 33, 33]
        #expect(child.wheelReport(lines: 1, column: 0, row: 0) == legacy)
        child.read("\u{1b}[?100")
        child.read("6h")
        let down = child.wheelReport(lines: -2, column: 9, row: 1)
        #expect(down == Array("\u{1b}[<65;10;2M\u{1b}[<65;10;2M".utf8))
        #expect(child.wheelReport(lines: 0, column: 0, row: 0) == nil)
        child.read("\u{1b}[?\(tracking)l")
        #expect(child.wheelReport(lines: 1, column: 0, row: 0) == nil)
        child.read("\u{1b}[?\(tracking)h\u{1b}[?1006l")
        #expect(child.wheelReport(lines: 1, column: 0, row: 0) == legacy)
    }

    @Test
    func wheelUsesTheLivePageAndCurrentGeometry() throws {
        var child = try terminal(10, 2, showing: "a\r\nb\r\nc\u{1b}[?1000;1006h")
        child.scroll(by: 1)
        #expect(child.wheelReport(lines: 1, column: 2, row: 1) == nil)
        child.read("\u{1b}[?1049h")
        #expect(child.wheelReport(lines: 1, column: 20, row: -1) == Array("\u{1b}[<64;10;1M".utf8))
        let limit = String(repeating: "\u{1b}[<65;1;1M", count: 500)
        #expect(child.wheelReport(lines: .min, column: 0, row: 0) == Array(limit.utf8))
        child.read("\u{1b}c")
        #expect(child.wheelReport(lines: 1, column: 2, row: 1) == nil)
    }

    @Test
    func linksFollowPrintedCellsAcrossStyleChangesAndScrolling() throws {
        var child = try terminal(10, 2)
        let url = "https://example.org/a;b"
        child.read("\u{1b}]8;id=x;\(url)\u{1b}")
        child.read("\\A\u{1b}[0m界\u{1b}]8;;\u{7}B\r\nC\r\nD")
        child.scroll(by: 1)
        let row = child.viewport()[0]
        #expect(row[0].style.hyperlink == url)
        #expect(row[1].style.hyperlink == url)
        #expect(row[3].style.hyperlink == nil)
        #expect(child.export() == "A界B\nC\nD\n")
        child.read("\u{1b}]8;;\(url)\u{7}\u{1b}]8;invalid\u{7}E")
        child.scroll(by: -1)
        #expect(child.viewport()[1][1].style.hyperlink == nil)
    }
}
