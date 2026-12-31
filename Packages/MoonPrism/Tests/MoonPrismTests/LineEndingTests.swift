// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

private let home = "\u{1b}[H"
private let report = "\u{1b}[6n"
private let enable = "\u{1b}[?69h"
private let disable = "\u{1b}[?69l"
private let narrow = enable + "\u{1b}[1;4s"

@Test func aBlankCellMayBeUnprintedOrAnEdit() throws {
    let (screen, start) = try transcript(8, 2)
    let path = try screen.feed("/file", from: start).state
    let space = try screen.feed([32], from: path).state
    let closed = try screen.feed("\r\n", from: path).state
    #expect(path.board == closed.board)
    try path.checked(.end(0, 5, .unknown))
    try space.checked(.end(0, 5, .printed(32)))
    try closed.checked(.end(0, 5, .lineFeed))
    let longer = try screen.feed([46], from: path).state.checked(.end(0, 5, .printed(46)))
    for command in ["\u{1b}[1;6H ", "\u{1b}[1;6H\u{1b}[P", "\r\u{1b}[2K/file"] {
        let changed = try screen.feed(command, from: longer).state
        #expect(changed.board.rows == space.board.rows)
        try changed.checked(.start(0, 5, .visible(row: 0)), .end(0, 5, .unknown))
    }
}

@Test func pendingWrapDoesNotPredictTheNextByte() throws {
    let (screen, pending) = try transcript(5, 2, after: "/file" + report)
    try #require(pending.wrapPending)
    let wrapped = try screen.feed([65], from: pending).state
    let separate = try screen.feed("\r\nA", from: pending).state
    let moved = try screen.feed("\u{1b}[2;1HA", from: pending).state
    #expect(wrapped.board.rows == separate.board.rows)
    #expect(wrapped.board.rows == moved.board.rows)
    try wrapped.checked(.end(0, 5, .screenWrap))
    try separate.checked(.end(0, 5, .lineFeed))
    try moved.checked(.end(0, 5, .unknown))
    try pending.checked(.end(0, 5, .unknown))
}

@Test func theSameRowsCanRequireDifferentLineBreaks() throws {
    for (width, height) in [(8, 2), (80, 24)] {
        let top = String(repeating: "A", count: width - 4) + "EFGH"
        let margin = "\u{1b}[1;5H" + top.dropFirst(4) + narrow + home + "AAAAI"
        let screen = try blank(width, height)
        let edge = try deliveries(top + "I", on: screen, length: width, expected: .screenWrap)
        let hard = try deliveries(top + "\r\nI", on: screen, length: width, expected: .lineFeed)
        let inset = try deliveries(margin, on: screen, length: 4, expected: .marginWrap)
        #expect(edge.board.rows[0] == Array(top.utf8))
        #expect(edge.board.rows[1][0] == 73)
        #expect(edge.board.rows == hard.board.rows)
        #expect(edge.board.rows == inset.board.rows)
        try inset.checked(
            .end(0, width, .unknown), .start(0, width, .unknown), .start(1, 1, .visible(row: 0)))
    }
}

private func deliveries(
    _ input: String, on screen: Screen, length: Int, expected: LineEnding
) throws -> StreamState {
    let start = try screen.stream(wrap: .delayed)
    let bytes = Array((input + disable + home).utf8)
    let whole = try screen.feed(bytes, from: start)
    let operations = whole.edits.map(\.operation)
    try whole.state.checked(.end(0, length, expected))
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
        try state.checked(.end(0, length, expected))
    }
    return whole.state
}

@Test func editingEitherSideCanBreakTheJoin() throws {
    let (screen, start) = try transcript(2, 2)
    let original = try screen.feed("ABc", from: start).state
    let lower = "\u{1b}[2;1H"
    for edit in [home + "AB", lower + "c", lower + "\u{1b}[P", lower + "\u{1b}[2K"] {
        try screen.feed(edit, from: original).state.checked(.end(0, 2, .unknown))
    }
    try screen.feed("\r\n", from: original).state.checked(
        .start(0, 1, .clipped), .end(0, 1, .lineFeed), .end(1, 1, .unknown))
    try original.checked(.end(0, 2, .screenWrap))
}

@Test func aLineFeedCanOnlyCloseTheRunItFollowed() throws {
    let screen = try blank(3, 2)
    let full = try screen.feed("abc", from: screen.stream()).state
    for (edit, expected) in [
        ("\u{1b}[1;3H", LineEnding.printed(99)), (home, .printed(99)),
        ("c", .unknown), ("\u{1b}[P", .unknown),
    ] {
        try screen.feed(edit + "\n", from: full).state.checked(
            .end(0, 3, .unknown), .end(0, 2, expected))
    }
    let hard = try screen.feed([10], from: full).state.checked(.end(0, 3, .lineFeed))
    let seed = try Screen(rows: hard.board.rows).stream()
    try seed.checked(.end(0, 3, .unknown))
    let repaint = try screen.feed(home + "abc", from: hard).state
    #expect(repaint.board.rows == hard.board.rows)
    try repaint.checked(.end(0, 3, .unknown))
    let partial = try screen.feed("\u{1b}[1;3Hc", from: hard).state
    #expect(partial.board.rows == hard.board.rows)
    try partial.checked(.end(0, 2, .unknown))
}

@Test func marginResetBeforeAndAfterWrapping() throws {
    let (screen, start) = try transcript(8, 2)
    let prefix = "X" + narrow + "ABCD" + report
    let pending = try screen.feed(prefix, from: start)
    #expect(pending.events.last == .cursor(1, 4))
    #expect(pending.state.wrapPending)
    let before = try screen.feed(disable + "X", from: pending.state).state
    let after = try screen.feed("X" + disable, from: pending.state).state
    #expect(before.board.rows[0] == Array("ABCX    ".utf8))
    try before.checked(.end(0, 4, .unknown))
    try after.checked(.end(0, 4, .marginWrap))
    try screen.feed(home + "\u{1b}[M", from: after).state.checked(
        .start(0, 1, .clipped), .end(0, 4, .unknown))
    try screen.feed(enable + "\u{1b}[1;8sABCDEFGHI", from: start).state.checked(
        .end(0, 8, .screenWrap))
}

@Test func unsupportedMarginOperationsRejectTheWholeChunk() throws {
    let (screen, start) = try transcript(8, 2)
    for command in [
        "\u{1b}[1;4s", enable + "\u{1b}[2;4s", enable + "\u{1b}[1;1s",
        enable + "\u{1b}[1;9s", narrow + "\u{1b}[1;5H", narrow + "\u{1b}[P",
        narrow + "123456789", narrow + "\n\n", "\u{1b}[?6h", "\u{1b}X",
    ] {
        #expect(throws: StreamError.self) {
            try screen.feed("X" + report + command, from: start)
        }
    }
    let first = try screen.feed(narrow + "1234\u{1b}[?6", from: start)
    #expect(first.edits.map(\.to.node) == [1, 2, 3, 4])
    #expect(throws: StreamError.invalidByte(offset: 1, byte: 120)) {
        try screen.feed("9x", from: first.state)
    }
    let accepted = try screen.feed("9lX", from: first.state).state
    #expect(accepted.board.rows[0] == Array("123X    ".utf8))
}
