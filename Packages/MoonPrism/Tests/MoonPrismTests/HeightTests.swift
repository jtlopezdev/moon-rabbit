// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

private func lines(_ state: StreamState) -> [String] {
    state.board.rows.map { String(decoding: $0, as: UTF8.self) }
}

@Test func onlyUsedRowsCompeteForHeight() throws {
    let screen = try blank(6, 3)
    for word in ["ABCDEFG", "ABXYZZG"] {
        let seed = try screen.stream(scrollbackLimit: 0)
        let parent = try screen.feed(word, from: seed).state
        for row in [1, 2, 3] {
            let placed = try screen.feed("\u{1b}[\(row);2H", from: parent).state
            let two = try screen.resize(rows: 2, from: placed)
            #expect(lines(two.state) == [String(word.prefix(6)), "G     "])
            try two.state.checked(.text(.max, word + "\n"))
            #expect(two.state.row == min(row - 1, 1) && two.state.column == 1)
            let one = try screen.resize(rows: 1, from: two.state)
            #expect(lines(one.state) == ["G     "])
            try one.state.checked(.text(.max, "G\n"))
            try parent.checked(.text(.max, word + "\n\n"))
        }
    }
}

@Test func restoringTextDoesNotReviveAnOffscreenWatch() throws {
    let (screen, full) = try transcript(4, 2, history: 1, after: "ABCDE")
    let first = try full.board.watch(row: 0, columns: 0..<4)
    let second = try full.board.watch(row: 1, columns: 0..<4)
    let one = try screen.resize(rows: 1, from: full)
    let loss = try #require(one.edits.first)
    #expect(lines(one.state) == ["E   "])
    try one.state.checked(.text(.max, "ABCDE\n"))
    let back = try screen.resize(rows: 2, from: one.state)
    #expect(back.state.board.rows == full.board.rows)
    let path = one.edits + back.edits
    let board = back.state.board
    let expected = try board.watch(row: 1, columns: 0..<4)
    #expect(first.follow(to: board.at, via: path) == .lost(by: loss))
    #expect(second.follow(to: board.at, via: path) == .live(expected))
}

@Test func movingTheCursorCannotDiscardTheLastWrittenRow() throws {
    let (screen, full) = try transcript(6, 3, history: 2, after: "ABCDEFG\r\nZ")
    for row in [2, 3] {
        let input = Array("\u{1b}[\(row);2H".utf8)
        let placed = try screen.feed(input, from: full).state
        let two = try screen.resize(rows: 2, from: placed).state
        #expect(lines(two) == ["G     ", "Z     "])
        #expect(two.row == row - 2 && two.column == 1)
        try two.checked(.text(.max, "ABCDEFG\nZ\n"))
        let back = try screen.resize(rows: 3, from: two).state
        #expect(back.board.rows == full.board.rows)
        #expect(back.row == placed.row && back.column == placed.column)
        try back.checked(.text(.max, "ABCDEFG\nZ\n"))
    }
}

@Test func growthReturnsNewestHistoryBeforeMakingSpace() throws {
    let (screen, full) = try transcript(6, 3, history: 2, after: "H\r\nI\r\nABCDEFG\r\nZ")
    let expected = "H\nI\nABCDEFG\nZ\n"
    for row in [2, 3] {
        let placed = try screen.feed("\u{1b}[\(row);2H", from: full).state
        let four = try screen.resize(rows: 4, from: placed).state
        #expect(lines(four) == ["I     ", "ABCDEF", "G     ", "Z     "])
        try four.checked(.text(.max, expected))
        let six = try screen.resize(rows: 6, from: four).state
        #expect(lines(six) == ["H     "] + lines(four) + ["      "])
        #expect(six.row == row + 1 && six.column == 1)
        try six.checked(.text(.max, expected + "\n"))
        let back = try screen.resize(rows: 3, from: six).state
        #expect(back.board.rows == placed.board.rows && back.row == placed.row)
        try back.checked(.text(.max, expected))
        try placed.checked(.text(.max, expected))
    }
}

@Test func initialAndAddedRowsBecomeRealOnUse() throws {
    for height in [1, 2] {
        let (screen, start) = try transcript(2, height, history: 0)
        let full = try screen.feed([65], from: start).state
        let parent = try screen.resize(rows: 2, from: full).state
        let bottom = "\u{1b}[2;1H"
        for (input, saved) in [
            ("", "A\n"), (bottom + "\u{1b}[6n", "A\n"), ("\n", ""),
            (bottom + " ", " \n"), (bottom + "Z", "Z\n"), ("BCD", "CD\n"),
            (bottom + "\u{1b}[2K", ""), (bottom + "\u{1b}[P", ""),
        ] {
            let sibling = try screen.feed(input, from: parent).state
            try screen.resize(rows: 1, from: sibling).state.checked(.text(.max, saved))
        }
        try parent.checked(.text(.max, "A\n\n"))
    }
}

@Test func physicalRowsKeepEvenEmptyIncomingJoins() throws {
    let (screen, wiped) = try transcript(2, 2, history: 2, after: "ABX\r\u{1b}[2K")
    let tall = try screen.resize(rows: 3, from: wiped).state
    #expect(lines(tall) == ["AB", "  ", "  "])
    try tall.checked(.text(.max, "AB\n\n"))
    try screen.feed([89], from: tall).state.checked(.text(.max, "ABY\n\n"))
    let scrolled = try screen.feed("\r\nC\r\nD", from: wiped).state
    let returned = try screen.resize(rows: 4, from: scrolled).state
    try returned.checked(.text(.max, "AB\nC\nD\n"))
    try screen.feed("\u{1b}[2;1HZ", from: returned).state.checked(.text(.max, "ABZ\nC\nD\n"))
}

@Test func wrappedHistoryCanShrinkGrowAndTurnOverAfterBranching() throws {
    let words = (0..<300).map { String($0) }
    for limit in [1, 127, 128, 129, 257, Int.max] {
        let (screen, start) = try transcript(3, 2, history: limit)
        // One chunk discards superseded departures before commit. Split
        // the input to rotate a full page before taking back any rows.
        let input = Array(words.dropLast(2).joined(separator: "\r\n").utf8)
        let filled = try screen.feed(input, from: start).state
        let full = try screen.feed("\r\n298\r\n299", from: filled).state
        let count = min(limit, 298)
        let tall = try screen.resize(rows: count + 2, from: full).state
        let kept = words.suffix(count + 2).joined(separator: "\n") + "\n"
        try tall.checked(.text(.max, kept))
        try screen.resize(rows: 3, from: full).state.checked(.text(.max, kept))
        let one = try screen.resize(rows: 1, from: tall).state
        let more = try screen.feed("\r\n300\r\n301", from: one).state
        let back = try screen.resize(rows: count + 1, from: more).state
        let all = words + ["300", "301"]
        let latest = all.suffix(min(limit, 301) + 1)
        #expect(
            lines(back).map { $0.split(separator: " ").joined() } == Array(all.suffix(count + 1)))
        try back.checked(.text(.max, latest.joined(separator: "\n") + "\n"))
        try full.checked(.text(.max, kept))
        try tall.checked(.text(.max, kept))
    }
}

@Test func heightRefusalsAndSameSizePreserveIdentityAndEvidence() throws {
    let (screen, seed) = try transcript(3, 2, history: 1)
    let other = try blank(3, 2)
    #expect(throws: ScreenError.foreignScreen) { try other.resize(rows: 2, from: seed) }
    #expect(throws: ScrollbackError.notRecorded) {
        try screen.resize(rows: 1, from: screen.stream())
    }
    for rows in [Int.min, 0, 65536, Int.max] {
        #expect(throws: ResizeError.invalidRows) { try screen.resize(rows: rows, from: seed) }
    }
    let active = try screen.feed("\u{1b}[?69h\u{1b}[1;2s", from: seed).state
    #expect(throws: ResizeError.activeMargins) { try screen.resize(rows: 3, from: active) }
    let same = try screen.resize(rows: 2, from: active)
    #expect(same.events.isEmpty && same.state.board == active.board)
    let disabled = try screen.feed("\u{1b}[?69l", from: same.state).state
    #expect(throws: ResizeError.requiresAddress) { try screen.resize(rows: 3, from: disabled) }
    let moved = try screen.feed("\u{1b}[H", from: disabled).state
    let large = try screen.resize(rows: 65535, from: moved)
    #expect(large.state.board.rowCount == 65535 && large.state.board.at.node == 1)
    #expect(large.events.count == 1)
    let edit = try #require(large.edits.first)
    #expect(throws: ResizeError.requiresStream) {
        try screen.apply(edit.operation, to: moved.board)
    }
}
