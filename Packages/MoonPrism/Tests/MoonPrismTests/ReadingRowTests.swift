// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

private func expectReading(_ rows: [ReadingRow], _ expected: String) {
    let limit = expected.utf8.count
    guard case .retained(let reading) = Reading.capture(rows: rows, byteLimit: limit) else {
        Issue.record("Exact budget rejected for \(expected.debugDescription)")
        return
    }
    #expect(reading.text.utf8.elementsEqual(expected.utf8))
    guard case .exceedsLimit = Reading.capture(rows: rows, byteLimit: limit - 1) else {
        Issue.record("An oversized reading must be rejected whole")
        return
    }
}

@Test func preservesPrintedSpacesAndOnlyHardBreaksBetweenRetainedRows() {
    let spaced = [
        ReadingRow(cells: [.blank, .text("A"), .blank, .text("B"), .text(" "), .blank]),
        ReadingRow(cells: [.blank, .blank]),
    ]
    expectReading(spaced, " A B ")
    let rows = [
        ReadingRow(cells: [.blank]),
        ReadingRow(cells: [.text("A"), .blank]),
        ReadingRow(cells: [.blank, .text("B")], continuesPrevious: true),
        ReadingRow(cells: []),
        ReadingRow(cells: [.text(" ")]),
        ReadingRow(cells: []),
    ]
    expectReading(rows, "\nA B\n\n ")
}

@Test func wideCellsConsumeOnlyTheirOwnColumnsEvenWhenMaskedOrMissing() {
    let wide = ReadingCell.text("界", wide: true)
    let masked = ReadingCell.concealed(wide: true)
    let empty = ReadingCell.text("", wide: true)
    let cases: [([ReadingCell], String)] = [
        ([wide, .blank, .blank, .text("A")], "界 A"),
        ([wide, .text(" "), wide], "界 界"),
        ([.concealed(), .blank], " "),
        ([masked, .blank], "  "),
        ([masked, .text("A"), .concealed()], " A "),
        ([masked], " "),
        ([empty, .blank, .text("x"), empty], "  x"),
        ([masked, empty], "  "),
    ]
    for (cells, expected) in cases {
        expectReading([ReadingRow(cells: cells)], expected)
    }
}

@Test func wrappingAWideGlyphKeepsOnlyWrittenSpaceAtTheMargin() {
    let next = ReadingRow(cells: [.text("界", wide: true), .blank], continuesPrevious: true)
    let gap = ReadingRow(cells: [.text("a"), .blank], continuesPrevious: true)
    let space = ReadingRow(cells: [.text("a"), .text(" ")], continuesPrevious: true)
    expectReading([gap, next], "a界")
    expectReading([space, next], "a 界")
}

@Test func joinsPreserveExactUnicodeBytes() {
    let rows = [
        ReadingRow(cells: [.text("é"), .text("e")]),
        ReadingRow(
            cells: [.text("\u{301}"), .text("👩🏽‍💻", wide: true), .blank, .text("!")],
            continuesPrevious: true),
    ]
    expectReading(rows, "ée\u{301}👩🏽‍💻!")
}

@Test func onlyNonemptyReadingsCanExceedTheBudget() {
    let blank = ReadingRow(cells: [.blank, .text("")])
    let printed = ReadingRow(cells: [.text(" ")])
    for limit in [Int.min, -1, 0] {
        guard case .empty = Reading.capture(rows: [], byteLimit: limit),
            case .empty = Reading.capture(rows: [blank, blank], byteLimit: limit),
            case .exceedsLimit = Reading.capture(rows: [printed], byteLimit: limit),
            case .exceedsLimit = Reading.capture(rows: [blank, blank, printed], byteLimit: limit)
        else {
            Issue.record("Unexpected capture at limit \(limit)")
            return
        }
    }
}

@Test func anOversizedRowEndsProjectionImmediately() {
    var visited = 0
    let rows = (0..<3).lazy.map { _ in
        visited += 1
        return ReadingRow(cells: [.text("界")])
    }
    guard case .exceedsLimit = Reading.capture(rows: rows, byteLimit: 2) else {
        Issue.record("Oversized first row must be rejected")
        return
    }
    #expect(visited == 1)
}
