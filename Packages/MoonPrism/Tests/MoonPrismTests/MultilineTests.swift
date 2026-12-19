// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

private let blank = Array("   ".utf8)

@Test func lineFeedKeepsTheColumnAndScrollsOnlyAtTheBottom() throws {
    let screen = try Screen(rows: [blank, Array("abc".utf8)])
    let start = try screen.stream(column: 1)
    let down = try screen.feed([10], from: start)
    #expect(down.state.board == start.board)
    #expect(down.events.isEmpty)
    #expect(down.state.row == 1)
    #expect(down.state.column == 1)

    let scroll = try screen.feed([10], from: down.state)
    #expect(scroll.edits.map(\.operation) == [.deleteTopRow])
    #expect(scroll.state.board.rows == [Array("abc".utf8), blank])
    #expect(scroll.state.row == 1)
    #expect(scroll.state.column == 1)
}

@Test func defaultRightMarginStillOverwrites() throws {
    let screen = try Screen(rows: [blank, blank])
    let printed = try screen.feed(Array("abcd".utf8), from: screen.stream())
    #expect(printed.state.board.rows == [Array("abd".utf8), blank])
    #expect(printed.state.column == 2)
}

@Test func pendingWrapSurvivesQueriesAndPartialSequences() throws {
    let screen = try Screen(rows: [blank, blank])
    let start = try screen.stream(column: 2, wrap: .delayed)
    #expect(!start.wrapPending)
    let prefix = try screen.feed(Array("x\u{1b}[".utf8), from: start)
    #expect(prefix.state.wrapPending)
    #expect(prefix.state.row == 0)
    #expect(prefix.state.column == 2)
    let paused = try screen.feed([], from: prefix.state)
    let queried = try screen.feed(Array("6n".utf8), from: paused.state)
    #expect(queried.events == [.reply(Array("\u{1b}[1;3R".utf8))])
    #expect(queried.state.wrapPending)
    let next = try screen.feed([89], from: queried.state)
    #expect(next.state.board.rows == [Array("  x".utf8), Array("Y  ".utf8)])
    #expect(!next.state.wrapPending)

    // The same cursor on the same board can have a different next write.
    let reset = try screen.feed(Array("1;3H".utf8), from: prefix.state)
    #expect(reset.state.board == queried.state.board)
    #expect(reset.state.row == queried.state.row)
    #expect(reset.state.column == queried.state.column)
    #expect(!reset.state.wrapPending)
    let overwrite = try screen.feed([89], from: reset.state)
    #expect(overwrite.state.board.rows == [Array("  Y".utf8), blank])
    #expect(overwrite.state.wrapPending)
}

@Test func buildPathMovesThenFallsOffTheTop() throws {
    let screen = try Screen(rows: [blank, blank])
    let output = try screen.feed(
        Array("ok\r\na.c".utf8), from: screen.stream(wrap: .delayed))
    let board = output.state.board
    #expect(board.rows == [Array("ok ".utf8), Array("a.c".utf8)])
    #expect(output.state.wrapPending)
    let watch = try board.watch(row: 1, columns: 0..<3)
    let sample = String(decoding: board.rows[1], as: UTF8.self)
    guard case .retained(let reading) = Reading.capture(sample, byteLimit: 3) else {
        Issue.record("The path should fit")
        return
    }

    let progress = try screen.feed(Array(":1".utf8), from: output.state)
    #expect(progress.state.board.rows == [Array("a.c".utf8), Array(":1 ".utf8)])
    let moved = try progress.state.board.watch(row: 0, columns: 0..<3)
    #expect(watch.follow(to: moved.at, via: progress.edits) == .live(moved))
    let done = try screen.feed(Array("\r\nok".utf8), from: progress.state)
    let loss = try #require(done.edits.first)
    #expect(loss.operation == .deleteTopRow)
    #expect(loss.to.depth == 9)
    let path = progress.edits + done.edits
    #expect(watch.follow(to: done.state.board.at, via: path) == .lost(by: loss))
    #expect(reading.text == "a.c")
}

@Test func explicitMotionAndEditingCancelPendingWrap() throws {
    let screen = try Screen(rows: [blank, blank])
    let start = try screen.stream(column: 2, wrap: .delayed)
    let full = try screen.feed([88], from: start)
    for (action, row, column) in [
        ("\r", 0, 0), ("\n", 1, 2), ("\r\n", 1, 0), ("\u{1b}[1;3H", 0, 2),
        ("\u{1b}[2K", 0, 2), ("\u{1b}[P", 0, 2), ("\u{1b}[M", 0, 2),
    ] {
        let step = try screen.feed(Array(action.utf8), from: full.state)
        #expect(!step.state.wrapPending)
        let printed = try screen.feed([89], from: step.state)
        #expect(printed.edits.map(\.operation) == [.put(row: row, column: column, byte: 89)])
    }
}

@Test func rejectedScrollAndReplyLeaveThePendingBranchIntact() throws {
    let screen = try Screen(rows: [blank])
    let start = try screen.stream(column: 2, wrap: .delayed)
    let full = try screen.feed([88], from: start)
    let rejected = Array("Y\u{1b}[6n\n\u{1b}[".utf8)
    #expect(throws: StreamError.invalidByte(offset: rejected.count, byte: 10)) {
        try screen.feed(rejected + [10], from: full.state)
    }
    let accepted = try screen.feed([89], from: full.state)
    #expect(accepted.edits.map(\.to.node) == [2, 3])
    #expect(accepted.edits.map(\.operation) == [.deleteTopRow, .put(row: 0, column: 0, byte: 89)])
    #expect(accepted.state.board.rows == [Array("Y  ".utf8)])
    let retry = try screen.feed([89], from: full.state)
    #expect(retry.state.board.rows == accepted.state.board.rows)
    let watch = try full.state.board.watch(row: 0, columns: 2..<3)
    let crossed = watch.follow(to: retry.state.board.at, via: accepted.edits)
    #expect(crossed == .unknown(from: accepted.state.board.at, to: retry.state.board.at))
}

@Test func everyPartitionOfAOneCellStreamPreservesScrollAndReplyOrder() throws {
    let raw = Array(" \u{1b}[6n \u{1b}[6n\n".utf8)
    let reply = StreamEvent.reply(Array("\u{1b}[1;1R".utf8))
    let put = ScreenOperation.put(row: 0, column: 0, byte: 32)
    for mask in 0..<(1 << (raw.count - 1)) {
        let screen = try Screen(rows: [[32]])
        var state = try screen.stream(wrap: .delayed)
        var events = [StreamEvent]()
        var edits = [Edit]()
        var start = 0
        for index in raw.indices where index == raw.count - 1 || mask & (1 << index) != 0 {
            let step = try screen.feed(Array(raw[start...index]), from: state)
            state = step.state
            events += step.events
            edits += step.edits
            start = index + 1
        }
        try #require(edits.map(\.operation) == [put, .deleteTopRow, put, .deleteTopRow])
        #expect(
            events == [
                .edit(edits[0]), reply, .edit(edits[1]), .edit(edits[2]), reply, .edit(edits[3]),
            ])
        #expect(state.board.rows == [[32]])
        #expect(state.board.at.depth == 4)
        #expect(!state.wrapPending)
    }
}

@Test func aSingleColumnWrapsAgainAfterEachWrite() throws {
    let screen = try Screen(rows: [[32], [32], [97]])
    let start = try screen.stream(row: 2, wrap: .delayed)
    let watch = try start.board.watch(row: 2, columns: 0..<1)
    let step = try screen.feed(Array("\n\nab".utf8), from: start)
    let edits = step.edits
    try #require(
        edits.map(\.operation) == [
            .deleteTopRow, .deleteTopRow, .put(row: 2, column: 0, byte: 97),
            .deleteTopRow, .put(row: 2, column: 0, byte: 98),
        ])
    #expect(watch.follow(to: step.state.board.at, via: edits) == .lost(by: edits[3]))
    #expect(step.state.board.rows == [[32], [97], [98]])
    #expect(step.state.wrapPending)
}
