// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

private func blank(_ columns: Int, rows: Int) throws -> Screen {
    try Screen(rows: Array(repeating: Array(repeating: 32, count: columns), count: rows))
}

private func file(_ state: StreamState) throws -> String {
    String(decoding: try state.scrollbackExport(byteLimit: .max), as: UTF8.self)
}

private func lines(_ state: StreamState) -> [String] {
    state.board.rows.map { String(decoding: $0, as: UTF8.self) }
}

@Test func onlyUsedRowsCompeteForHeight() throws {
    let screen = try blank(6, rows: 3)
    for word in ["ABCDEFG", "ABXYZZG"] {
        let seed = try screen.stream(scrollbackLimit: 0)
        let parent = try screen.feed(Array(word.utf8), from: seed).state
        for row in [1, 2, 3] {
            let placed = try screen.feed(Array("\u{1b}[\(row);2H".utf8), from: parent).state
            let two = try screen.resize(rows: 2, from: placed)
            #expect(lines(two.state) == [String(word.prefix(6)), "G     "])
            #expect(try file(two.state) == word + "\n")
            #expect(two.state.row == min(row - 1, 1) && two.state.column == 1)
            let one = try screen.resize(rows: 1, from: two.state)
            #expect(lines(one.state) == ["G     "])
            #expect(try file(one.state) == "G\n")
            #expect(try file(parent) == word + "\n\n")
        }
    }
}

@Test func restoringTextDoesNotReviveAnOffscreenWatch() throws {
    let screen = try blank(4, rows: 2)
    let start = try screen.stream(scrollbackLimit: 1)
    let full = try screen.feed(Array("ABCDE".utf8), from: start).state
    let first = try full.board.watch(row: 0, columns: 0..<4)
    let second = try full.board.watch(row: 1, columns: 0..<4)
    let one = try screen.resize(rows: 1, from: full)
    let loss = try #require(one.edits.first)
    #expect(lines(one.state) == ["E   "])
    #expect(try file(one.state) == "ABCDE\n")
    let back = try screen.resize(rows: 2, from: one.state)
    #expect(back.state.board.rows == full.board.rows)
    let path = one.edits + back.edits
    let board = back.state.board
    let expected = try board.watch(row: 1, columns: 0..<4)
    #expect(first.follow(to: board.at, via: path) == .lost(by: loss))
    #expect(second.follow(to: board.at, via: path) == .live(expected))
}

@Test func movingTheCursorCannotDiscardTheLastWrittenRow() throws {
    let screen = try blank(6, rows: 3)
    let seed = try screen.stream(scrollbackLimit: 2)
    let full = try screen.feed(Array("ABCDEFG\r\nZ".utf8), from: seed).state
    for row in [2, 3] {
        let input = Array("\u{1b}[\(row);2H".utf8)
        let placed = try screen.feed(input, from: full).state
        let two = try screen.resize(rows: 2, from: placed).state
        #expect(lines(two) == ["G     ", "Z     "])
        #expect(two.row == row - 2 && two.column == 1)
        #expect(try file(two) == "ABCDEFG\nZ\n")
        let back = try screen.resize(rows: 3, from: two).state
        #expect(back.board.rows == full.board.rows)
        #expect(back.row == placed.row && back.column == placed.column)
        #expect(try file(back) == "ABCDEFG\nZ\n")
    }
}

@Test func growthReturnsNewestHistoryBeforeMakingSpace() throws {
    let screen = try blank(6, rows: 3)
    let seed = try screen.stream(scrollbackLimit: 2)
    let full = try screen.feed(Array("H\r\nI\r\nABCDEFG\r\nZ".utf8), from: seed).state
    let expected = "H\nI\nABCDEFG\nZ\n"
    for row in [2, 3] {
        let placed = try screen.feed(Array("\u{1b}[\(row);2H".utf8), from: full).state
        let four = try screen.resize(rows: 4, from: placed).state
        #expect(lines(four) == ["I     ", "ABCDEF", "G     ", "Z     "])
        #expect(try file(four) == expected)
        let six = try screen.resize(rows: 6, from: four).state
        #expect(lines(six) == ["H     "] + lines(four) + ["      "])
        #expect(six.row == row + 1 && six.column == 1)
        #expect(try file(six) == expected + "\n")
        let back = try screen.resize(rows: 3, from: six).state
        #expect(back.board.rows == placed.board.rows && back.row == placed.row)
        #expect(try file(back) == expected)
        #expect(try file(placed) == expected)
    }
}

@Test func initialAndAddedRowsBecomeRealOnUse() throws {
    for height in [1, 2] {
        let screen = try blank(2, rows: height)
        let start = try screen.stream(scrollbackLimit: 0)
        let full = try screen.feed([65], from: start).state
        let parent = try screen.resize(rows: 2, from: full).state
        let bottom = "\u{1b}[2;1H"
        for (input, saved) in [
            ("", "A\n"), (bottom + "\u{1b}[6n", "A\n"), ("\n", ""),
            (bottom + " ", " \n"), (bottom + "Z", "Z\n"), ("BCD", "CD\n"),
            (bottom + "\u{1b}[2K", ""), (bottom + "\u{1b}[P", ""),
        ] {
            let sibling = try screen.feed(Array(input.utf8), from: parent).state
            let short = try screen.resize(rows: 1, from: sibling).state
            #expect(try file(short) == saved)
        }
        #expect(try file(parent) == "A\n\n")
    }
}

@Test func physicalRowsKeepEvenEmptyIncomingJoins() throws {
    let screen = try blank(2, rows: 2)
    let seed = try screen.stream(scrollbackLimit: 2)
    let wiped = try screen.feed(Array("ABX\r\u{1b}[2K".utf8), from: seed).state
    let tall = try screen.resize(rows: 3, from: wiped).state
    #expect(lines(tall) == ["AB", "  ", "  "])
    #expect(try file(tall) == "AB\n\n")
    let typed = try screen.feed([89], from: tall).state
    #expect(try file(typed) == "ABY\n\n")
    let scrolled = try screen.feed(Array("\r\nC\r\nD".utf8), from: wiped).state
    let returned = try screen.resize(rows: 4, from: scrolled).state
    #expect(try file(returned) == "AB\nC\nD\n")
    let rewrite = try screen.feed(Array("\u{1b}[2;1HZ".utf8), from: returned).state
    #expect(try file(rewrite) == "ABZ\nC\nD\n")
}

@Test func wrappedHistoryCanShrinkGrowAndTurnOverAfterBranching() throws {
    let words = (0..<300).map { String($0) }
    for limit in [1, 127, 128, 129, 257, Int.max] {
        let screen = try blank(3, rows: 2)
        let start = try screen.stream(scrollbackLimit: limit)
        // One chunk discards superseded departures before commit. Split
        // the input to rotate a full page before taking back any rows.
        let input = Array(words.dropLast(2).joined(separator: "\r\n").utf8)
        let filled = try screen.feed(input, from: start).state
        let full = try screen.feed(Array("\r\n298\r\n299".utf8), from: filled).state
        let count = min(limit, 298)
        let tall = try screen.resize(rows: count + 2, from: full).state
        let kept = words.suffix(count + 2).joined(separator: "\n") + "\n"
        #expect(try file(tall) == kept)
        let partial = try screen.resize(rows: 3, from: full).state
        #expect(try file(partial) == kept)
        let one = try screen.resize(rows: 1, from: tall).state
        let more = try screen.feed(Array("\r\n300\r\n301".utf8), from: one).state
        let back = try screen.resize(rows: count + 1, from: more).state
        let all = words + ["300", "301"]
        let latest = all.suffix(min(limit, 301) + 1)
        #expect(
            lines(back).map { $0.split(separator: " ").joined() } == Array(all.suffix(count + 1)))
        #expect(try file(back) == latest.joined(separator: "\n") + "\n")
        #expect(try file(full) == kept)
        #expect(try file(tall) == kept)
    }
}

@Test func heightRefusalsAndSameSizePreserveIdentityAndEvidence() throws {
    let screen = try blank(3, rows: 2)
    let seed = try screen.stream(scrollbackLimit: 1)
    let other = try blank(3, rows: 2)
    #expect(throws: ScreenError.foreignScreen) { try other.resize(rows: 2, from: seed) }
    #expect(throws: ScrollbackError.notRecorded) {
        try screen.resize(rows: 1, from: screen.stream())
    }
    for rows in [Int.min, 0, 65536, Int.max] {
        #expect(throws: ResizeError.invalidRows) { try screen.resize(rows: rows, from: seed) }
    }
    let active = try screen.feed(Array("\u{1b}[?69h\u{1b}[1;2s".utf8), from: seed).state
    #expect(throws: ResizeError.activeMargins) { try screen.resize(rows: 3, from: active) }
    let same = try screen.resize(rows: 2, from: active)
    #expect(same.events.isEmpty && same.state.board == active.board)
    let disabled = try screen.feed(Array("\u{1b}[?69l".utf8), from: same.state).state
    #expect(throws: ResizeError.requiresAddress) { try screen.resize(rows: 3, from: disabled) }
    let moved = try screen.feed(Array("\u{1b}[H".utf8), from: disabled).state
    let large = try screen.resize(rows: 65535, from: moved)
    #expect(large.state.board.rowCount == 65535 && large.state.board.at.node == 1)
    #expect(large.events.count == 1)
    let edit = try #require(large.edits.first)
    #expect(throws: ResizeError.requiresStream) {
        try screen.apply(edit.operation, to: moved.board)
    }
}
