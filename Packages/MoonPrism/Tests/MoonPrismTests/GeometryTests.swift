// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

@Test func oneGeometryObservationHasNoIntermediateEviction() throws {
    let (screen, state) = try transcript(6, 1, history: 0, after: "ABCD")
    let mark = try state.board.watch(row: 0, columns: 0..<4)
    let direct = try screen.resize(columns: 2, rows: 2, from: state)
    #expect(direct.events.count == 1)
    #expect(direct.state.board.at.node == state.board.at.node + 1)
    #expect(direct.state.board.rows == [[65, 66], [67, 68]])
    try direct.state.checked(.text(100, "ABCD\n"))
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
    let (screen, state) = try transcript(6, 1, history: 0, after: "ABCD")
    let wide = try screen.resize(rows: 2, from: state)
    try screen.resize(columns: 2, from: wide.state).state.checked(.text(100, "ABCD\n"))
    let narrow = try screen.resize(columns: 2, from: state)
    try narrow.state.checked(.text(100, "CD\n"))
    try screen.resize(rows: 2, from: narrow.state).state.checked(.text(100, "CD\n\n"))
    try state.checked(.text(100, "ABCD\n"))
}

@Test func simultaneousChangeUsesUnusedRowsAndHonorsBreaks() throws {
    let (screen, state) = try transcript(6, 3, history: 0, after: "ABCD")
    let two = try screen.resize(columns: 2, rows: 2, from: state)
    try two.state.checked(.text(100, "ABCD\n"))
    let above = try screen.feed("\u{1b}[3;6H", from: state).state
    let clamped = try screen.resize(columns: 2, rows: 2, from: above).state
    #expect(clamped.board.rows == two.state.board.rows)
    #expect(clamped.row == 1 && clamped.column == 1 && !clamped.wrapPending)
    let hard = try screen.feed([13, 10], from: state).state
    try screen.resize(columns: 2, rows: 2, from: hard).state.checked(.text(100, "CD\n\n"))
    let four = try screen.resize(columns: 2, rows: 4, from: state).state
    try four.checked(.text(100, "ABCD\n\n\n"), .start(3, 1, .unknown))
    try screen.feed("\u{1b}[4;1HX", from: four).state.checked(.start(3, 1, .visible(row: 3)))
}

@Test func sameAxisRequestsDelegateWithoutExtraEdits() throws {
    let (screen, state) = try transcript(6, 2, history: 0, after: "ABCD")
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
    try thin.state.checked(.text(100, "D\n\n"))
    try narrow.state.checked(.text(100, "D\n\n"))
}

@Test func strictWidthChangeKeepsTheTrailingBlankRow() throws {
    let (screen, start) = try transcript(3, 2, history: 0)
    let wide = try screen.feed("abc\u{1b}[6n", from: start)
    let initial = StreamEvent.cursor(1, 3)
    #expect(wide.events == wide.edits.map(StreamEvent.edit) + [initial])
    let narrow = try screen.resize(columns: 2, rows: 2, from: wide.state)
    try narrow.state.checked(.text(100, "c\n\n"))
    let next = try screen.feed("X\u{1b}[6n", from: narrow.state)
    let reply = StreamEvent.cursor(1, 2)
    #expect(next.events == next.edits.map(StreamEvent.edit) + [reply])
    try next.state.checked(.bytes(100, Array("cX\n\n".utf8)))
    try wide.state.checked(.text(100, "abc\n\n"))
}
