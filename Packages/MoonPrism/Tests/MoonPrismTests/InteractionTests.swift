// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

@Test func readingSurvivesARepaintThatEndsFollowing() throws {
    let row = Array(":file.swift".utf8)
    let screen = try Screen(rows: [row, row])
    let start = try screen.stream()
    let span = 1..<row.count
    let watch = try start.board.watch(row: 1, columns: span)
    let reading = try #require(selectedPath(in: start.board, columns: span))

    // Remove the line above, then the prefix. Pause in the next control sequence.
    let prefix = try screen.feed(Array("\u{1b}[M\u{1b}[P\u{1b}[".utf8), from: start)
    let moved = try prefix.state.board.watch(row: 0, columns: 0..<10)
    #expect(watch.follow(to: moved.at, via: prefix.edits) == .live(moved))

    // Both processes ask for the cursor. Only one repaints the first letter.
    let query = try screen.feed(Array("6n".utf8), from: prefix.state)
    let repaint = try screen.feed(Array("6nf\r".utf8), from: prefix.state)
    let reply = StreamEvent.reply(Array("\u{1b}[1;1R".utf8))
    #expect(query.events == [reply])
    #expect(repaint.state.board.rows == query.state.board.rows)
    #expect(repaint.state.column == query.state.column)
    let loss = try #require(repaint.edits.first)
    #expect(repaint.events == [reply, .edit(loss)])
    #expect(loss.operation == .put(row: 0, column: 0, byte: 102))
    #expect(loss.to.depth == 3)
    #expect(watch.follow(to: query.state.board.at, via: prefix.edits) == .live(moved))
    #expect(
        watch.follow(to: repaint.state.board.at, via: prefix.edits + repaint.edits)
            == .lost(by: loss))
    #expect(reading.text == "file.swift")
}

private func selectedPath(in board: Board, columns: Range<Int>) -> Reading? {
    let sample = String(decoding: board.rows[1][columns], as: UTF8.self)
    guard case .retained(let reading) = Reading.capture(sample, byteLimit: 10) else { return nil }
    return reading
}
