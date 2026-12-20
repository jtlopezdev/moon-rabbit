// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

private let home = "\u{1b}[H"
private let report = "\u{1b}[6n"
private let enable = "\u{1b}[?69h"
private let disable = "\u{1b}[?69l"
private let narrow = enable + "\u{1b}[1;4s"

private func blank(width: Int = 8, height: Int = 2) throws -> Screen {
    try Screen(rows: Array(repeating: Array(repeating: 32, count: width), count: height))
}

@Test func aBlankCellMayBeUnprintedOrAnEdit() throws {
    let screen = try blank()
    let start = try screen.stream(wrap: .delayed)
    let path = try screen.feed(Array("/file".utf8), from: start).state
    let space = try screen.feed([32], from: path).state
    let closed = try screen.feed(Array("\r\n".utf8), from: path).state
    #expect(path.board == closed.board)
    #expect(try path.lineEnding(row: 0, prefixLength: 5) == .unknown)
    #expect(try space.lineEnding(row: 0, prefixLength: 5) == .printed(32))
    #expect(try closed.lineEnding(row: 0, prefixLength: 5) == .lineFeed)
    let longer = try screen.feed([46], from: path).state
    #expect(try longer.lineEnding(row: 0, prefixLength: 5) == .printed(46))
    for command in ["\u{1b}[1;6H ", "\u{1b}[1;6H\u{1b}[P", "\r\u{1b}[2K/file"] {
        let changed = try screen.feed(Array(command.utf8), from: longer).state
        #expect(changed.board.rows == space.board.rows)
        #expect(try changed.lineStart(row: 0, prefixLength: 5) == .visible(row: 0))
        #expect(try changed.lineEnding(row: 0, prefixLength: 5) == .unknown)
    }
}

@Test func pendingWrapDoesNotPredictTheNextByte() throws {
    let screen = try blank(width: 5)
    let start = try screen.stream(wrap: .delayed)
    let pending = try screen.feed(Array(("/file" + report).utf8), from: start).state
    try #require(pending.wrapPending)
    let wrapped = try screen.feed([65], from: pending).state
    let separate = try screen.feed(Array("\r\nA".utf8), from: pending).state
    let moved = try screen.feed(Array("\u{1b}[2;1HA".utf8), from: pending).state
    #expect(wrapped.board.rows == separate.board.rows)
    #expect(wrapped.board.rows == moved.board.rows)
    #expect(try wrapped.lineEnding(row: 0, prefixLength: 5) == .screenWrap)
    #expect(try separate.lineEnding(row: 0, prefixLength: 5) == .lineFeed)
    #expect(try moved.lineEnding(row: 0, prefixLength: 5) == .unknown)
    #expect(try pending.lineEnding(row: 0, prefixLength: 5) == .unknown)
}

@Test func theSameRowsCanRequireDifferentLineBreaks() throws {
    for (width, height) in [(8, 2), (80, 24)] {
        let top = String(repeating: "A", count: width - 4) + "EFGH"
        let margin = "\u{1b}[1;5H" + top.dropFirst(4) + narrow + home + "AAAAI"
        let screen = try blank(width: width, height: height)
        let edge = try deliveries(top + "I", on: screen, length: width, expected: .screenWrap)
        let hard = try deliveries(top + "\r\nI", on: screen, length: width, expected: .lineFeed)
        let inset = try deliveries(margin, on: screen, length: 4, expected: .marginWrap)
        #expect(edge.board.rows[0] == Array(top.utf8))
        #expect(edge.board.rows[1][0] == 73)
        #expect(edge.board.rows == hard.board.rows)
        #expect(edge.board.rows == inset.board.rows)
        #expect(try inset.lineEnding(row: 0, prefixLength: width) == .unknown)
        #expect(try inset.lineStart(row: 0, prefixLength: width) == .unknown)
        #expect(try inset.lineStart(row: 1, prefixLength: 1) == .visible(row: 0))
    }
}

private func deliveries(
    _ input: String, on screen: Screen, length: Int, expected: LineEnding
) throws -> StreamState {
    let start = try screen.stream(wrap: .delayed)
    let bytes = Array((input + disable + home).utf8)
    let whole = try screen.feed(bytes, from: start)
    let operations = whole.edits.map(\.operation)
    #expect(try whole.state.lineEnding(row: 0, prefixLength: length) == expected)
    for split in bytes.indices {
        let parts =
            split == 0 ? bytes.map { [$0] } : [Array(bytes[..<split]), Array(bytes[split...])]
        var state = start
        var edits = [Edit]()
        for part in parts {
            let step = try screen.feed(part, from: state)
            state = step.state
            edits += step.edits
            #expect(step.events.count == step.edits.count)
        }
        #expect(state.board.rows == whole.state.board.rows)
        #expect(state.row == 0 && state.column == 0 && !state.wrapPending)
        #expect(edits.map(\.operation) == operations)
        #expect(try state.lineEnding(row: 0, prefixLength: length) == expected)
    }
    return whole.state
}

@Test func editingEitherSideCanBreakTheJoin() throws {
    let screen = try blank(width: 2)
    let start = try screen.stream(wrap: .delayed)
    let original = try screen.feed(Array("ABc".utf8), from: start).state
    let lower = "\u{1b}[2;1H"
    for edit in [home + "AB", lower + "c", lower + "\u{1b}[P", lower + "\u{1b}[2K"] {
        let changed = try screen.feed(Array(edit.utf8), from: original).state
        #expect(try changed.lineEnding(row: 0, prefixLength: 2) == .unknown)
    }
    let clipped = try screen.feed(Array("\r\n".utf8), from: original).state
    #expect(try clipped.lineStart(row: 0, prefixLength: 1) == .clipped)
    #expect(try clipped.lineEnding(row: 0, prefixLength: 1) == .lineFeed)
    #expect(try clipped.lineEnding(row: 1, prefixLength: 1) == .unknown)
    #expect(try original.lineEnding(row: 0, prefixLength: 2) == .screenWrap)
}

@Test func aLineFeedCanOnlyCloseTheRunItFollowed() throws {
    let screen = try blank(width: 3)
    let full = try screen.feed(Array("abc".utf8), from: screen.stream()).state
    for (edit, expected) in [
        ("\u{1b}[1;3H", LineEnding.printed(99)), (home, .printed(99)),
        ("c", .unknown), ("\u{1b}[P", .unknown),
    ] {
        let changed = try screen.feed(Array((edit + "\n").utf8), from: full).state
        #expect(try changed.lineEnding(row: 0, prefixLength: 3) == .unknown)
        #expect(try changed.lineEnding(row: 0, prefixLength: 2) == expected)
    }
    let hard = try screen.feed([10], from: full).state
    #expect(try hard.lineEnding(row: 0, prefixLength: 3) == .lineFeed)
    let seed = try Screen(rows: hard.board.rows).stream()
    #expect(try seed.lineEnding(row: 0, prefixLength: 3) == .unknown)
    let repaint = try screen.feed(Array((home + "abc").utf8), from: hard).state
    #expect(repaint.board.rows == hard.board.rows)
    #expect(try repaint.lineEnding(row: 0, prefixLength: 3) == .unknown)
    let partial = try screen.feed(Array("\u{1b}[1;3Hc".utf8), from: hard).state
    #expect(partial.board.rows == hard.board.rows)
    #expect(try partial.lineEnding(row: 0, prefixLength: 2) == .unknown)
}

@Test func marginResetBeforeAndAfterWrapping() throws {
    let screen = try blank()
    let start = try screen.stream(wrap: .delayed)
    let prefix = "X" + narrow + "ABCD" + report
    let pending = try screen.feed(Array(prefix.utf8), from: start)
    #expect(pending.events.last == .reply(Array("\u{1b}[1;4R".utf8)))
    #expect(pending.state.wrapPending)
    let before = try screen.feed(Array((disable + "X").utf8), from: pending.state).state
    let after = try screen.feed(Array(("X" + disable).utf8), from: pending.state).state
    #expect(before.board.rows[0] == Array("ABCX    ".utf8))
    #expect(try before.lineEnding(row: 0, prefixLength: 4) == .unknown)
    #expect(try after.lineEnding(row: 0, prefixLength: 4) == .marginWrap)
    let evict = try screen.feed(Array((home + "\u{1b}[M").utf8), from: after).state
    #expect(try evict.lineStart(row: 0, prefixLength: 1) == .clipped)
    #expect(try evict.lineEnding(row: 0, prefixLength: 4) == .unknown)
    let full = try screen.feed(Array((enable + "\u{1b}[1;8sABCDEFGHI").utf8), from: start)
    #expect(try full.state.lineEnding(row: 0, prefixLength: 8) == .screenWrap)
}

@Test func unsupportedMarginOperationsRejectTheWholeChunk() throws {
    let screen = try blank()
    let start = try screen.stream(wrap: .delayed)
    for command in [
        "\u{1b}[1;4s", enable + "\u{1b}[2;4s", enable + "\u{1b}[1;1s",
        enable + "\u{1b}[1;9s", narrow + "\u{1b}[1;5H", narrow + "\u{1b}[P",
        narrow + "123456789", narrow + "\n\n", "\u{1b}[?6h", "\u{1b}X",
    ] {
        #expect(throws: StreamError.self) {
            try screen.feed(Array(("X" + report + command).utf8), from: start)
        }
    }
    let first = try screen.feed(Array((narrow + "1234\u{1b}[?6").utf8), from: start)
    #expect(first.edits.map(\.to.node) == [1, 2, 3, 4])
    #expect(throws: StreamError.invalidByte(offset: 1, byte: 120)) {
        try screen.feed(Array("9x".utf8), from: first.state)
    }
    let accepted = try screen.feed(Array("9lX".utf8), from: first.state).state
    #expect(accepted.board.rows[0] == Array("123X    ".utf8))
}
