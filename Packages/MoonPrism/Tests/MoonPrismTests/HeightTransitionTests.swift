// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

@Test func heightRetainsPrintEvidenceOnlyWhileVisible() throws {
    let (screen, full) = try transcript(2, 2, history: 1, after: "ABCD")
    let tall = try screen.resize(rows: 4, from: full).state
    try tall.checked(
        .start(1, 2, .visible(row: 0)), .end(0, 2, .screenWrap), .start(3, 1, .unknown))
    try screen.feed("E\r\n", from: tall).state.checked(
        .end(1, 2, .screenWrap), .start(2, 1, .visible(row: 0)), .end(2, 1, .lineFeed))
    let one = try screen.resize(rows: 1, from: full).state.checked(.start(0, 2, .clipped))
    let back = try screen.resize(rows: 2, from: one).state
    #expect(back.board.rows == full.board.rows)
    try back.checked(.start(0, 2, .unknown), .start(1, 2, .unknown), .end(1, 1, .printed(68)))
    try full.checked(.end(0, 2, .screenWrap))
}

@Test func clippingThePrintingCursorDoesNotWrapOrCloseANewRow() throws {
    let (screen, full) = try transcript(2, 2, history: 1, after: "A\r\nB\u{1b}[HAX")
    #expect(full.wrapPending)
    let one = try screen.resize(rows: 1, from: full).state
    #expect(!one.wrapPending && one.row == 0 && one.column == 1)
    let put = try screen.feed([89], from: one)
    #expect(put.edits.count == 1)
    try put.state.checked(.text(50, "AX\nBY\n"), .end(0, 1, .unknown))
    let back = try screen.resize(rows: 2, from: one).state
    try screen.feed([10], from: back).state.checked(.end(0, 1, .unknown))
}

@Test func interruptedReportsPreserveReplyOrderAndPendingWrap() throws {
    let (screen, full) = try transcript(2, 2, history: 2, after: "ABCD")
    let prefix = Array("\u{1b}[".utf8)
    for cut in 0...prefix.count {
        let part = try screen.feed(Array(prefix[..<cut]), from: full).state
        let parsed = try screen.feed(Array(prefix[cut...]), from: part).state
        let one = try screen.resize(rows: 1, from: parsed)
        #expect(one.state.wrapPending)
        let step = try screen.feed("6n\u{1b}[6nE", from: one.state)
        let reply = StreamEvent.cursor(1, 2)
        #expect(step.events.prefix(2) == [reply, reply])
        #expect(step.edits.map(\.operation) == [.deleteTopRow, .put(row: 0, column: 0, byte: 69)])
        try step.state.checked(.text(50, "ABCDE\n"))
        try full.checked(.text(50, "ABCD\n"))
    }
}

@Test func addressCompletionUsesTheCurrentHeightAndLeavesParentsUsable() throws {
    let (screen, full) = try transcript(2, 2, history: 1, after: "A")
    let address = Array("\u{1b}[3;2H".utf8)
    for split in 1..<address.count {
        let partial = try screen.feed(Array(address[..<split]), from: full).state
        let tail = Array(address[split...]) + [90]
        #expect(throws: StreamError.invalidByte(offset: address.count - split - 1, byte: 72)) {
            try screen.feed(tail, from: partial)
        }
        let grown = try screen.resize(rows: 3, from: partial)
        let next = try screen.feed(tail, from: grown.state)
        try next.state.checked(.text(50, "A\n\n Z\n"))
        #expect(next.state.board.at.node == grown.state.board.at.node + 1)
    }
}

@Test func widthHeightAndPrintAreOrderedActions() throws {
    let (screen, full) = try transcript(2, 2, history: 0, after: "ABCD")
    let narrow = try screen.resize(columns: 1, from: full)
    let short = try screen.resize(rows: 1, from: full)
    let wide = try screen.resize(columns: 4, from: full)
    let shortWide = try screen.resize(columns: 4, from: short.state)
    let wideShort = try screen.resize(rows: 1, from: wide.state)
    try narrow.state.checked(.text(50, "CD\n"))
    try short.state.checked(.text(50, "CD\n"))
    try wide.state.checked(.text(50, "ABCD\n\n"))
    try shortWide.state.checked(.text(50, "CD\n"))
    try wideShort.state.checked(.text(50, "ABCD\n"))
    try screen.feed([69], from: wideShort.state).state.checked(.text(50, "E\n"))
    let before = try screen.feed([69], from: full)
    let first = try screen.resize(columns: 4, from: before.state)
    try first.state.checked(.text(50, "CDE\n\n"))
    try screen.resize(rows: 1, from: first.state).state.checked(.text(50, "CDE\n"))
}

@Test func heightShiftsEveryWatchFragmentAndValidatesSiblings() throws {
    let (screen, parent) = try transcript(4, 1, history: 1, after: "ABCD")
    let tall = try screen.resize(rows: 2, from: parent)
    let mark = try tall.state.board.watch(row: 0, columns: 1..<4)
    let narrow = try screen.resize(columns: 2, from: tall.state)
    let one = try screen.resize(rows: 1, from: narrow.state)
    let sibling = try screen.resize(rows: 1, from: narrow.state)
    let edit = try #require(one.edits.first)
    guard case .reflow(let mapping) = edit.operation else {
        Issue.record("Missing reflow")
        return
    }
    #expect(mapping.columns == 2 && mapping.rows == 1)
    #expect(edit.from == narrow.state.board.at && edit.to.depth == edit.from.depth + 1)
    let path = narrow.edits + one.edits
    #expect(mark.follow(to: edit.to, via: path) == .lost(by: edit))
    let other = sibling.state.board.at
    #expect(mark.follow(to: other, via: path) == .unknown(from: edit.to, to: other))
    let bottom = try tall.state.board.watch(row: 1, columns: 0..<1)
    let drop = try screen.resize(rows: 1, from: tall.state)
    let loss = try #require(drop.edits.first)
    #expect(bottom.follow(to: loss.to, via: drop.edits) == .lost(by: loss))
}
