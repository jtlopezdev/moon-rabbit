// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import Testing

@testable import MoonPrism

private func page(_ columns: Int, _ rows: Int, limit: Int = 3, alternate: Bool = false) -> LivePage
{
    LivePage(columns: columns, rows: rows, historyLimit: limit, alternate: alternate)
}

private func write(_ text: String, _ page: inout LivePage, wrap: Bool = true, insert: Bool = false)
{
    for scalar in text.unicodeScalars {
        page.print(scalar, style: LiveStyle(), wrap: wrap, insert: insert)
    }
}

private func letters(_ page: LivePage, back: Int = 0) -> [String] {
    page.viewport(back: back).map { $0.map(\.text).joined() }
}

@Test func alternateColumnsRemainIndependentOfTheViewport() {
    for text in ["ABCDEFG", "ABXYZZG"] {
        var grid = page(6, 2, alternate: true)
        write(text, &grid)
        grid.resize(columns: 2, rows: 2)
        #expect(letters(grid) == ["AB", "G"])
        #expect(grid.export() == text + "\n")
        let parent = grid
        grid.resize(columns: 6, rows: 2)
        #expect(letters(grid) == [String(text.prefix(6)), "G"])
        grid.lineFeed()
        #expect(grid.historyCount == 0)
        #expect(letters(parent) == ["AB", "G"])
    }
}

@Test func oneObservedGeometryCannotDiscardAWordThatFits() {
    var grid = page(4, 1, limit: 0)
    write("ABCD", &grid)
    grid.save()
    grid.move(row: 0, column: 1)
    grid.resize(columns: 2, rows: 2)
    #expect(letters(grid) == ["AB", "CD"])
    #expect(grid.row == 0 && grid.column == 1)
    grid.restore()
    #expect(grid.row == 1 && grid.column == 1 && grid.pending)
    grid.resize(columns: 4, rows: 1)
    #expect(grid.export() == "ABCD\n")
    #expect(grid.pending)
    write("E", &grid)
    #expect(grid.export() == "E\n")
}

@Test func graphemesStayTogetherAcrossWrapsAndEdits() {
    var grid = page(4, 2)
    write("\u{301}e\u{301}👩‍💻", &grid)
    #expect(grid.column == 3)
    write("界", &grid)
    #expect(grid.cells.map { $0.map(\.width) } == [[1, 2, 0, 1], [2, 0, 1, 1]])
    #expect(Array(grid.export().utf8) == Array("e\u{301}👩‍💻界\n".utf8))
    grid.resize(columns: 3, rows: 2)
    #expect(grid.column == 2 && grid.row == 1)
    grid.resize(columns: 2, rows: 2)
    #expect(grid.column == 1 && grid.row == 1 && grid.pending)
    #expect(grid.export() == "é👩‍💻界\n")
    grid.move(row: 0, column: 1)
    write("!", &grid)
    #expect(grid.cells[0].map(\.width) == [1, 1])
    #expect(grid.export() == "é !界\n")
    grid.move(row: 1, column: 0)
    grid.eraseCells(1)
    #expect(grid.cells[1] == [LiveCell(), LiveCell()])
}

@Test func presentationSelectorsCanChangeCellWidth() {
    var grid = page(3, 2)
    write("AB❤", &grid)
    #expect(grid.pending)
    write("\u{fe0f}", &grid)
    #expect(grid.export() == "AB❤️\n")
    #expect(grid.cells[1].map(\.width) == [2, 0, 1])
    grid.move(row: 0, column: 0)
    write("❤️", &grid, insert: true)
    #expect(grid.cells[0].map(\.text) == ["❤️", "", "A"])
    grid.move(row: 0, column: 0)
    write("1234", &grid, wrap: false)
    #expect(!grid.pending && grid.column == 2)
    #expect(letters(grid)[0] == "124")
}

@Test func wideGlyphClippingCannotLeakHalves() {
    var grid = page(4, 1, alternate: true)
    write("A界B", &grid)
    grid.resize(columns: 2, rows: 1)
    #expect(grid.cells[0].map(\.text) == ["A", ""])
    grid.resize(columns: 4, rows: 1)
    #expect(grid.export() == "A界B\n")
    grid.move(row: 0, column: 0)
    grid.editCells(2)
    #expect(grid.export() == "  A\n")
    grid.move(row: 0, column: 1)
    write("界B", &grid)
    grid.move(row: 0, column: 1)
    grid.editCells(-1)
    #expect(grid.export() == "  B\n")
    grid.move(row: 0, column: 3)
    grid.editCells(1)
    grid.eraseCells(Int.max)
    #expect(grid.export() == "  B\n")
}

@Test func liveExportsRespectPrintedSpacesAndConcealment() {
    var grid = page(6, 1)
    var style = LiveStyle()
    style.concealed = true
    grid.move(row: 0, column: 1)
    write("W ", &grid)
    grid.print("界", style: style, wrap: true, insert: false)
    grid.print("x", style: style, wrap: true, insert: false)
    #expect(grid.export() == " W    \n")
    grid.resize(columns: 3, rows: 1)
    #expect(grid.export() == " W    \n")
    #expect(grid.cells[0].allSatisfy { $0.style.concealed })
}

@Test func liveMarginsKeepDeparturesOutOfHistory() {
    var grid = page(3, 4)
    for (i, text) in ["A", "B", "C", "D"].enumerated() {
        grid.move(row: i, column: 0)
        write(text, &grid)
    }
    grid.margins(top: 1, bottom: 2)
    grid.margins(top: 3, bottom: 1)
    grid.editLines(1)
    grid.move(row: 1, column: 0)
    grid.reverseIndex()
    #expect(letters(grid) == ["A", "", "B", "D"])
    grid.editLines(-1)
    #expect(letters(grid) == ["A", "B", "", "D"])
    grid.editLines(1)
    grid.move(row: 2, column: 0)
    grid.lineFeed()
    #expect(letters(grid) == ["A", "B", "", "D"])
    grid.reverseIndex()
    #expect(grid.row == 1)
    grid.move(row: 3, column: 0)
    grid.lineFeed()
    #expect(grid.row == 3 && grid.historyCount == 0 && grid.scrollCount == 0)
}

@Test func liveHistoryOrderingSurvivesWrapAndPartialReturn() {
    var grid = page(2, 2, limit: 3)
    write("AABBCCDDEEFFGG", &grid)
    #expect(grid.historyCount == 3 && grid.scrollCount == 5)
    #expect(letters(grid, back: .max) == ["CC", "DD"])
    #expect(letters(grid, back: 1) == ["EE", "FF"])
    let parent = grid
    grid.resize(columns: 2, rows: 3)
    #expect(letters(grid, back: 1) == ["DD", "EE", "FF"])
    #expect(grid.export() == "CCDDEEFFGG\n" && grid.pending)
    grid.resize(columns: 2, rows: 1)
    #expect(grid.export() == "DDEEFFGG\n")
    write("H", &grid)
    #expect(grid.export() == "EEFFGGH\n")
    grid.eraseDisplay(3)
    #expect(grid.export() == "H\n" && grid.historyCount == 0)
    #expect(parent.export() == "CCDDEEFFGG\n")
}

@Test func liveGeometryUsesUnusedRowsBeforeEviction() {
    var grid = page(6, 4)
    write("ABCDEFG", &grid)
    grid.move(row: 1, column: 0)
    grid.lineFeed()
    write("Z", &grid)
    grid.save()
    grid.move(row: 3, column: 4)
    grid.resize(columns: 3, rows: 2)
    #expect(grid.export() == "ABCDEFG\nZ\n")
    #expect(grid.row == 1 && grid.column == 2)
    grid.restore()
    #expect(grid.row == 1 && grid.column == 1)
    grid.resize(columns: 6, rows: 3)
    #expect(letters(grid) == ["ABCDEF", "G", "Z"])
    grid.resize(columns: 6, rows: 3)
    grid.resize(columns: 6, rows: 4)
    grid.resize(columns: 6, rows: 2)
    #expect(grid.export() == "ABCDEFG\nZ\n")
}

@Test func liveErasuresPreserveOnlyOutsideSpelling() {
    var base = page(2, 3)
    write("ABCDEF", &base)
    base.move(row: 1, column: 0)
    var grid = base
    grid.eraseLine(9)
    grid.eraseDisplay(9)
    #expect(grid.export() == "ABCDEF\n")
    grid.eraseDisplay(1)
    #expect(grid.export() == "\n D\nEF\n")
    grid.eraseLine(2)
    #expect(grid.export() == "\n\nEF\n")
    grid = base
    grid.move(row: 1, column: 1)
    grid.eraseDisplay(0)
    #expect(grid.export() == "ABC\n\n")
    grid.eraseDisplay(2)
    #expect(grid.export() == "\n\n\n")
    grid.resize(columns: 2, rows: 1)
    #expect(grid.export().isEmpty)
}

@Test func narrowingAcrossAnUnwrittenGapDoesNotArmAWrap() {
    var grid = page(6, 2)
    write("A", &grid)
    grid.move(row: 0, column: 2)
    grid.resize(columns: 2, rows: 2)
    write("B", &grid)
    #expect(letters(grid) == ["AB", ""])
}

@Test func overwritingOneWideHalfDoesNotExportTheOther() {
    var grid = page(3, 1)
    write("A界", &grid)
    grid.move(row: 0, column: 1)
    write("B", &grid)
    #expect(grid.export() == "AB\n")
    grid.resize(columns: 2, rows: 1)
    #expect(grid.historyCount == 0 && grid.pending)
}

@Test func deletingVisibleColumnsNeverPullsInHiddenAlternateText() {
    var grid = page(6, 1, alternate: true)
    write("ABCDEF", &grid)
    grid.resize(columns: 2, rows: 1)
    grid.move(row: 0, column: 0)
    grid.editCells(-1)
    #expect(letters(grid) == ["B"])
}

@Test func wideWrapGapIsAbsentFromTheStoredRow() {
    var grid = page(4, 2)
    write("a界", &grid)
    grid.resize(columns: 2, rows: 2)
    #expect(grid.lines.map { $0.cells.count } == [1, 2])
    #expect(grid.pending && grid.lastPrint?.column == 0 && grid.lastPrint?.row == 1)
}
