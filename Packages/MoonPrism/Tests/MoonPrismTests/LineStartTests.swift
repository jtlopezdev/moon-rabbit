// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

private let host = "https://example.org"
private let path = "/guide.txt"
private let ending = "\r\nnext\r\nlast"
private let home = "\u{1b}[1;1H"
private let restore = "\u{1b}[3;5H"
private let report = "\u{1b}[6n"

private func origin(_ state: StreamState) throws -> LineStart {
    try state.lineStart(row: 0, prefixLength: path.utf8.count)
}

@Test func theSameEditsCanHideDifferentBeginnings() throws {
    let screen = try blank(19, 3)
    let prefix = try screen.feed(host, from: screen.stream(wrap: .delayed))
    try #require(prefix.state.wrapPending)
    func branch(_ separator: String) throws -> StreamStep {
        try screen.feed(separator + path + ending + report, from: prefix.state)
    }
    let tail = try branch("")
    let fresh = try branch("\r\n")
    #expect(tail.state.board.rows == fresh.state.board.rows)
    #expect(tail.edits.map(\.operation) == fresh.edits.map(\.operation))
    for step in [tail, fresh] {
        #expect(step.events.last == .cursor(3, 5))
        #expect(step.state.row == 2 && step.state.column == 4 && !step.state.wrapPending)
        #expect(step.state.board.rows[0].starts(with: path.utf8))
    }
    #expect(try origin(tail.state) == .clipped)
    #expect(try origin(fresh.state) == .visible(row: 0))
    #expect(try origin(tail.state) == .clipped)
}

@Test func rewritingTheSameSpellingChangesWhatWeKnow() throws {
    let (screen, start) = try transcript(19, 3)
    let clipped = try screen.feed(host + path + ending, from: start).state
    let painted = try screen.feed(home + path + restore, from: clipped)
    let separate = try screen.feed("x\r\n" + path + ending, from: start)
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
    let (screen, start) = try transcript(19, 3)
    let clipped = try screen.feed(host + path + ending, from: start).state
    for (command, first) in [(home + "/", LineStart.visible(row: 0)), ("\u{1b}[1;2Hg", .clipped)] {
        let partial = try screen.feed(command, from: clipped).state
        #expect(partial.board.rows == clipped.board.rows)
        try partial.checked(.start(0, 1, first))
        #expect(try origin(partial) == .unknown)
    }
    let gap = try screen.feed(home + "/\u{1b}[1;3Huide.txt", from: clipped)
    #expect(gap.state.board.rows == clipped.board.rows)
    #expect(try origin(gap.state) == .unknown)
    let erased = try screen.feed(home + "\u{1b}[2K", from: clipped)
    try erased.state.checked(.start(0, 1, .unknown))
    let rewritten = try screen.feed(path, from: erased.state)
    #expect(try origin(rewritten.state) == .visible(row: 0))
}

@Test func deletingDoesNotPromoteAnUnobservedStart() throws {
    let (screen, start) = try transcript(19, 3)
    let remove = "\u{1b}[P"
    let printed = try screen.feed("abcde", from: start)
    try screen.feed("\u{1b}[1;3H" + remove, from: printed.state).state.checked(
        .start(0, 2, .visible(row: 0)), .start(0, 3, .unknown))
    try screen.feed("\r" + remove, from: printed.state).state.checked(.start(0, 1, .unknown))
}

@Test func aSurvivingWrapCannotAttachToAReplacementRow() throws {
    let (screen, start) = try transcript(19, 3)
    let both = try screen.feed(host + path, from: start).state
    try both.checked(.start(1, 10, .visible(row: 0)))
    for command in [home + host, home + "\u{1b}[2K" + host, home + "\u{1b}[P" + host] {
        let replaced = try screen.feed(command, from: both)
        #expect(replaced.state.board.rows == both.board.rows)
        try replaced.state.checked(.start(1, 10, .unknown))
    }
    let hard = try screen.feed(host + "\r\n" + path, from: start).state
    try screen.feed(home + host, from: hard).state.checked(.start(1, 10, .visible(row: 1)))
}

@Test func deletingThePredecessorChangesOnlyTheWrappedBranch() throws {
    let (screen, start) = try transcript(19, 3)
    for (separator, expected) in [("", LineStart.clipped), ("\r\n", .visible(row: 0))] {
        let input = host + separator + path + home + "\u{1b}["
        let before = try screen.feed(input, from: start).state
        let expectedRow = separator.isEmpty ? 0 : 1
        try before.checked(.start(1, 10, .visible(row: expectedRow)))
        let after = try screen.feed([77], from: before).state
        #expect(after.board.rows[0] == before.board.rows[1])
        #expect(try origin(after) == expected)
        try before.checked(.start(1, 10, .visible(row: expectedRow)))
    }
}

@Test func aRejectedWrappedWriteCannotAlterASavedContinuation() throws {
    let (screen, start) = try transcript(19, 1)
    let pending = try screen.feed(host + "\u{1b}[", from: start).state
    #expect(throws: StreamError.invalidByte(offset: 3, byte: 0)) {
        try screen.feed([54, 110, 47, 0], from: pending)
    }
    try pending.checked(.start(0, 19, .visible(row: 0)))
    let accepted = try screen.feed("6n" + path, from: pending)
    #expect(accepted.edits.first?.to.node == 20)
    #expect(accepted.events.first == .cursor(1, 19))
    #expect(try origin(accepted.state) == .clipped)
    let hard = try screen.feed("6n\r\n" + path, from: pending)
    #expect(hard.state.board.rows == accepted.state.board.rows)
    #expect(try origin(hard.state) == .visible(row: 0))
}

@Test func invalidPrefixesAreDifferentFromMissingEvidence() throws {
    let start = try blank(19, 3).stream()
    for (row, length) in [(-1, 1), (3, 1), (0, 0), (1, -1), (2, 20)] {
        #expect(throws: ScreenError.invalidAddress) {
            try start.lineStart(row: row, prefixLength: length)
        }
        #expect(throws: ScreenError.invalidAddress) {
            try start.lineEnding(row: row, prefixLength: length)
        }
    }
    try start.checked(.start(2, 19, .unknown))
}

@Test func fixedActionsAreIndependentOfTransportBoundaries() throws {
    let first = host + report + report + path + "\r\nnext\r"
    let second = "\n" + report + "last"
    let (target, start) = try transcript(19, 3)
    for split in 0...first.utf8.count {
        let bytes = Array(first.utf8)
        let prefix = try target.feed(Array(bytes[..<split]), from: start)
        let before = try target.feed(Array(bytes[split...]), from: prefix.state)
        try before.state.checked(.start(1, 10, .visible(row: 0)))
        let after = try target.feed(second, from: before.state)
        #expect(try origin(after.state) == .clipped)
        let events = prefix.events + before.events + after.events
        let reply = StreamEvent.cursor(1, 19)
        #expect(events[19] == reply && events[20] == reply)
        let scroll = try #require(after.edits.first)
        #expect(scroll.operation == .deleteTopRow)
        #expect(after.events.first == .edit(scroll))
        #expect(after.events[1] == .cursor(3, 1))
    }
}

@Test func changingThePredecessorCannotEraseHowTheNextRowWasWritten() throws {
    let (screen, start) = try transcript(2, 2)
    let both = try screen.feed("ABc", from: start).state
    let watch = try both.board.watch(row: 1, columns: 0..<1)
    for edit in ["A", "\u{1b}[P", "\u{1b}[2K"] {
        let changed = try screen.feed(home + edit, from: both)
        try changed.state.checked(.start(1, 1, .unknown))
        let dropped = try screen.feed(home + "\u{1b}[M", from: changed.state)
        let cell = try dropped.state.board.watch(row: 0, columns: 0..<1)
        let path = changed.edits + dropped.edits
        #expect(watch.follow(to: cell.at, via: path) == .live(cell))
        try dropped.state.checked(.start(0, 1, .clipped))
    }
}
