// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

private let host = "https://example.org"
private let path = "/guide.txt"
private let ending = "\r\nnext\r\nlast"
private let home = "\u{1b}[1;1H"
private let restore = "\u{1b}[3;5H"
private let report = "\u{1b}[6n"

private func blankScreen(height: Int = 3) throws -> Screen {
    try Screen(rows: Array(repeating: Array(repeating: 32, count: 19), count: height))
}

private func origin(_ state: StreamState) throws -> LineStart {
    try state.lineStart(row: 0, prefixLength: path.utf8.count)
}

@Test func theSameEditsCanHideDifferentBeginnings() throws {
    let screen = try blankScreen()
    let prefix = try screen.feed(Array(host.utf8), from: screen.stream(wrap: .delayed))
    try #require(prefix.state.wrapPending)
    func branch(_ separator: String) throws -> StreamStep {
        try screen.feed(Array((separator + path + ending + report).utf8), from: prefix.state)
    }
    let tail = try branch("")
    let fresh = try branch("\r\n")
    #expect(tail.state.board.rows == fresh.state.board.rows)
    #expect(tail.edits.map(\.operation) == fresh.edits.map(\.operation))
    for step in [tail, fresh] {
        #expect(step.events.last == .reply(Array("\u{1b}[3;5R".utf8)))
        #expect(step.state.row == 2 && step.state.column == 4 && !step.state.wrapPending)
        #expect(step.state.board.rows[0].starts(with: path.utf8))
    }
    #expect(try origin(tail.state) == .clipped)
    #expect(try origin(fresh.state) == .visible(row: 0))
    #expect(try origin(tail.state) == .clipped)
}

@Test func rewritingTheSameSpellingChangesWhatWeKnow() throws {
    let screen = try blankScreen()
    let start = try screen.stream(wrap: .delayed)
    let clipped = try screen.feed(Array((host + path + ending).utf8), from: start).state
    let painted = try screen.feed(Array((home + path + restore).utf8), from: clipped)
    let separate = try screen.feed(Array(("x\r\n" + path + ending).utf8), from: start)
    #expect(clipped.board.rows == painted.state.board.rows)
    #expect(clipped.board.rows == separate.state.board.rows)
    #expect(try origin(clipped) == .clipped)
    #expect(try origin(painted.state) == .visible(row: 0))
    #expect(try origin(separate.state) == .visible(row: 0))
    let snapshot = try Screen(rows: clipped.board.rows)
    #expect(try origin(snapshot.stream(wrap: .delayed)) == .unknown)
    let watch = try clipped.board.watch(row: 0, columns: 0..<10)
    let first = try #require(painted.edits.first)
    #expect(watch.follow(to: painted.state.board.at, via: painted.edits) == .lost(by: first))
}

@Test func aPartialRepaintDoesNotAdoptTheOldSuffix() throws {
    let screen = try blankScreen()
    let start = try screen.stream(wrap: .delayed)
    let clipped = try screen.feed(Array((host + path + ending).utf8), from: start).state
    for (command, first) in [(home + "/", LineStart.visible(row: 0)), ("\u{1b}[1;2Hg", .clipped)] {
        let partial = try screen.feed(Array(command.utf8), from: clipped).state
        #expect(partial.board.rows == clipped.board.rows)
        #expect(try partial.lineStart(row: 0, prefixLength: 1) == first)
        #expect(try origin(partial) == .unknown)
    }
    let gap = try screen.feed(Array((home + "/\u{1b}[1;3Huide.txt").utf8), from: clipped)
    #expect(gap.state.board.rows == clipped.board.rows)
    #expect(try origin(gap.state) == .unknown)
    let erased = try screen.feed(Array((home + "\u{1b}[2K").utf8), from: clipped)
    #expect(try erased.state.lineStart(row: 0, prefixLength: 1) == .unknown)
    let rewritten = try screen.feed(Array(path.utf8), from: erased.state)
    #expect(try origin(rewritten.state) == .visible(row: 0))
}

@Test func deletingDoesNotPromoteAnUnobservedStart() throws {
    let screen = try blankScreen()
    let start = try screen.stream(wrap: .delayed)
    let remove = "\u{1b}[P"
    let printed = try screen.feed(Array("abcde".utf8), from: start)
    let shifted = try screen.feed(Array(("\u{1b}[1;3H" + remove).utf8), from: printed.state)
    #expect(try shifted.state.lineStart(row: 0, prefixLength: 2) == .visible(row: 0))
    #expect(try shifted.state.lineStart(row: 0, prefixLength: 3) == .unknown)
    let fromLeft = try screen.feed(Array(("\r" + remove).utf8), from: printed.state)
    #expect(try fromLeft.state.lineStart(row: 0, prefixLength: 1) == .unknown)
}

@Test func aSurvivingWrapCannotAttachToAReplacementRow() throws {
    let screen = try blankScreen()
    let start = try screen.stream(wrap: .delayed)
    let both = try screen.feed(Array((host + path).utf8), from: start).state
    #expect(try both.lineStart(row: 1, prefixLength: 10) == .visible(row: 0))
    for command in [home + host, home + "\u{1b}[2K" + host, home + "\u{1b}[P" + host] {
        let replaced = try screen.feed(Array(command.utf8), from: both)
        #expect(replaced.state.board.rows == both.board.rows)
        #expect(try replaced.state.lineStart(row: 1, prefixLength: 10) == .unknown)
    }
    let hard = try screen.feed(Array((host + "\r\n" + path).utf8), from: start).state
    let replaced = try screen.feed(Array((home + host).utf8), from: hard)
    #expect(try replaced.state.lineStart(row: 1, prefixLength: 10) == .visible(row: 1))
}

@Test func deletingThePredecessorChangesOnlyTheWrappedBranch() throws {
    let screen = try blankScreen()
    let start = try screen.stream(wrap: .delayed)
    for (separator, expected) in [("", LineStart.clipped), ("\r\n", .visible(row: 0))] {
        let input = host + separator + path + home + "\u{1b}["
        let before = try screen.feed(Array(input.utf8), from: start).state
        let expectedRow = separator.isEmpty ? 0 : 1
        #expect(try before.lineStart(row: 1, prefixLength: 10) == .visible(row: expectedRow))
        let after = try screen.feed([77], from: before).state
        #expect(after.board.rows[0] == before.board.rows[1])
        #expect(try origin(after) == expected)
        #expect(try before.lineStart(row: 1, prefixLength: 10) == .visible(row: expectedRow))
    }
}

@Test func aRejectedWrappedWriteCannotAlterASavedContinuation() throws {
    let screen = try blankScreen(height: 1)
    let start = try screen.stream(wrap: .delayed)
    let pending = try screen.feed(Array((host + "\u{1b}[").utf8), from: start).state
    #expect(throws: StreamError.invalidByte(offset: 3, byte: 0)) {
        try screen.feed([54, 110, 47, 0], from: pending)
    }
    #expect(try pending.lineStart(row: 0, prefixLength: 19) == .visible(row: 0))
    let accepted = try screen.feed(Array(("6n" + path).utf8), from: pending)
    #expect(accepted.edits.first?.to.node == 20)
    #expect(accepted.events.first == .reply(Array("\u{1b}[1;19R".utf8)))
    #expect(try origin(accepted.state) == .clipped)
    let hard = try screen.feed(Array(("6n\r\n" + path).utf8), from: pending)
    #expect(hard.state.board.rows == accepted.state.board.rows)
    #expect(try origin(hard.state) == .visible(row: 0))
}

@Test func invalidPrefixesAreDifferentFromMissingEvidence() throws {
    let start = try blankScreen().stream()
    for (row, length) in [(-1, 1), (3, 1), (0, 0), (1, -1), (2, 20)] {
        #expect(throws: ScreenError.invalidAddress) {
            try start.lineStart(row: row, prefixLength: length)
        }
        #expect(throws: ScreenError.invalidAddress) {
            try start.lineEnding(row: row, prefixLength: length)
        }
    }
    #expect(try start.lineStart(row: 2, prefixLength: 19) == .unknown)
}

@Test func fixedActionsAreIndependentOfTransportBoundaries() throws {
    let first = host + report + report + path + "\r\nnext\r"
    let second = "\n" + report + "last"
    let target = try blankScreen()
    let start = try target.stream(wrap: .delayed)
    for split in 0...first.utf8.count {
        let bytes = Array(first.utf8)
        let prefix = try target.feed(Array(bytes[..<split]), from: start)
        let before = try target.feed(Array(bytes[split...]), from: prefix.state)
        #expect(try before.state.lineStart(row: 1, prefixLength: 10) == .visible(row: 0))
        let after = try target.feed(Array(second.utf8), from: before.state)
        #expect(try origin(after.state) == .clipped)
        let events = prefix.events + before.events + after.events
        let reply = StreamEvent.reply(Array("\u{1b}[1;19R".utf8))
        #expect(events[19] == reply && events[20] == reply)
        let scroll = try #require(after.edits.first)
        #expect(scroll.operation == .deleteTopRow)
        #expect(after.events.first == .edit(scroll))
        #expect(after.events[1] == .reply(Array("\u{1b}[3;1R".utf8)))
    }
}

@Test func changingThePredecessorCannotEraseHowTheNextRowWasWritten() throws {
    let screen = try Screen(rows: [[32, 32], [32, 32]])
    let start = try screen.stream(wrap: .delayed)
    let both = try screen.feed(Array("ABc".utf8), from: start).state
    let watch = try both.board.watch(row: 1, columns: 0..<1)
    for edit in ["A", "\u{1b}[P", "\u{1b}[2K"] {
        let changed = try screen.feed(Array((home + edit).utf8), from: both)
        #expect(try changed.state.lineStart(row: 1, prefixLength: 1) == .unknown)
        let dropped = try screen.feed(Array((home + "\u{1b}[M").utf8), from: changed.state)
        let cell = try dropped.state.board.watch(row: 0, columns: 0..<1)
        let path = changed.edits + dropped.edits
        #expect(watch.follow(to: cell.at, via: path) == .live(cell))
        #expect(try dropped.state.lineStart(row: 0, prefixLength: 1) == .clipped)
    }
}
