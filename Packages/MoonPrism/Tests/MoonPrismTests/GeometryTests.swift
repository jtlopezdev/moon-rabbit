// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

private func word(rows: Int, limit: Int = 0) throws -> (Screen, StreamState) {
    let screen = try Screen(rows: Array(repeating: Array("      ".utf8), count: rows))
    let seed = try screen.stream(scrollbackLimit: limit)
    return (screen, try screen.feed(Array("ABCD".utf8), from: seed).state)
}

private func saved(_ state: StreamState) throws -> String {
    String(decoding: try state.scrollbackExport(byteLimit: 100), as: UTF8.self)
}

@Test func oneGeometryObservationHasNoIntermediateEviction() throws {
    let (screen, state) = try word(rows: 1)
    let mark = try state.board.watch(row: 0, columns: 0..<4)
    let direct = try screen.resize(columns: 2, rows: 2, from: state)
    #expect(direct.events.count == 1)
    #expect(direct.state.board.at.node == state.board.at.node + 1)
    #expect(direct.state.board.rows == [[65, 66], [67, 68]])
    #expect(try saved(direct.state) == "ABCD\n")
    #expect(direct.state.row == 1 && direct.state.column == 1 && direct.state.wrapPending)
    let target = direct.state.board.at
    guard case .live(let next) = mark.follow(to: target, via: direct.edits) else {
        Issue.record("Both halves fit the observed rectangle")
        return
    }
    #expect(next.spans.map(\.row) == [0, 1])
    #expect(next.spans.map(\.columns) == [0..<2, 0..<2])
    let back = try screen.resize(columns: 6, rows: 1, from: direct.state)
    #expect(back.state.board.rows == state.board.rows)
    #expect(back.state.column == 4 && !back.state.wrapPending)
}

@Test func twoSeparateObservationsCanActuallyEvictThePrefix() throws {
    let (screen, state) = try word(rows: 1)
    let wide = try screen.resize(rows: 2, from: state)
    let retained = try screen.resize(columns: 2, from: wide.state)
    #expect(try saved(retained.state) == "ABCD\n")
    let narrow = try screen.resize(columns: 2, from: state)
    #expect(try saved(narrow.state) == "CD\n")
    let lost = try screen.resize(rows: 2, from: narrow.state)
    #expect(try saved(lost.state) == "CD\n\n")
    #expect(try saved(state) == "ABCD\n")
}

@Test func simultaneousChangeUsesUnusedRowsAndHonorsBreaks() throws {
    let (screen, state) = try word(rows: 3)
    let two = try screen.resize(columns: 2, rows: 2, from: state)
    #expect(try saved(two.state) == "ABCD\n")
    let above = try screen.feed(Array("\u{1b}[3;6H".utf8), from: state).state
    let clamped = try screen.resize(columns: 2, rows: 2, from: above).state
    #expect(clamped.board.rows == two.state.board.rows)
    #expect(clamped.row == 1 && clamped.column == 1 && !clamped.wrapPending)
    let hard = try screen.feed([13, 10], from: state).state
    let clipped = try screen.resize(columns: 2, rows: 2, from: hard)
    #expect(try saved(clipped.state) == "CD\n\n")
    let four = try screen.resize(columns: 2, rows: 4, from: state).state
    #expect(try saved(four) == "ABCD\n\n\n")
    #expect(try four.lineStart(row: 3, prefixLength: 1) == .unknown)
    let next = try screen.feed(Array("\u{1b}[4;1HX".utf8), from: four)
    #expect(try next.state.lineStart(row: 3, prefixLength: 1) == .visible(row: 3))
}

@Test func sameAxisRequestsDelegateWithoutExtraEdits() throws {
    let (screen, state) = try word(rows: 2)
    for (width, height, failure) in [
        (3, 0, ResizeError.invalidRows), (0, 1, .invalidColumns), (7, Int.max, .invalidRows),
    ] {
        #expect(throws: failure) { try screen.resize(columns: width, rows: height, from: state) }
    }
    let same = try screen.resize(columns: 6, rows: 2, from: state)
    #expect(same.events.isEmpty && same.state.board == state.board)
    let small = try screen.resize(columns: 6, rows: 1, from: state)
    let short = try screen.resize(rows: 1, from: state)
    #expect(small.edits.map(\.operation) == short.edits.map(\.operation))
    #expect(small.state.board.at.node == state.board.at.node + 1)
    #expect(short.state.board.at.node == state.board.at.node + 2)
    let thin = try screen.resize(columns: 3, rows: 2, from: state)
    let narrow = try screen.resize(columns: 3, from: state)
    #expect(thin.edits.map(\.operation) == narrow.edits.map(\.operation))
    #expect(try saved(thin.state) == "D\n\n")
    #expect(try saved(narrow.state) == "D\n\n")
}

@Test func strictWidthChangeKeepsTheTrailingBlankRow() throws {
    let screen = try Screen(rows: [[32, 32, 32], [32, 32, 32]])
    let start = try screen.stream(scrollbackLimit: 0)
    let wide = try screen.feed(Array("abc\u{1b}[6n".utf8), from: start)
    let initial = StreamEvent.reply(Array("\u{1b}[1;3R".utf8))
    #expect(wide.events == wide.edits.map(StreamEvent.edit) + [initial])
    let narrow = try screen.resize(columns: 2, rows: 2, from: wide.state)
    #expect(try saved(narrow.state) == "c\n\n")
    let next = try screen.feed(Array("X\u{1b}[6n".utf8), from: narrow.state)
    let reply = StreamEvent.reply(Array("\u{1b}[1;2R".utf8))
    #expect(next.events == next.edits.map(StreamEvent.edit) + [reply])
    #expect(try next.state.scrollbackExport(byteLimit: 100) == Array("cX\n\n".utf8))
    #expect(try saved(wide.state) == "abc\n\n")
}
