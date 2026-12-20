// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

private func fixture(_ text: String, limit: Int = 1) throws -> (Screen, StreamState) {
    let screen = try Screen(rows: [[32, 32], [32, 32]])
    let start = try screen.stream(scrollbackLimit: limit)
    return (screen, try screen.feed(Array(text.utf8), from: start).state)
}

private func saved(_ state: StreamState) throws -> String {
    String(decoding: try state.scrollbackExport(byteLimit: 50), as: UTF8.self)
}

@Test func heightRetainsPrintEvidenceOnlyWhileVisible() throws {
    let (screen, full) = try fixture("ABCD")
    let tall = try screen.resize(rows: 4, from: full).state
    #expect(try tall.lineStart(row: 1, prefixLength: 2) == .visible(row: 0))
    #expect(try tall.lineEnding(row: 0, prefixLength: 2) == .screenWrap)
    #expect(try tall.lineStart(row: 3, prefixLength: 1) == .unknown)
    let typed = try screen.feed(Array("E\r\n".utf8), from: tall).state
    #expect(try typed.lineEnding(row: 1, prefixLength: 2) == .screenWrap)
    #expect(try typed.lineStart(row: 2, prefixLength: 1) == .visible(row: 0))
    #expect(try typed.lineEnding(row: 2, prefixLength: 1) == .lineFeed)
    let one = try screen.resize(rows: 1, from: full).state
    #expect(try one.lineStart(row: 0, prefixLength: 2) == .clipped)
    let back = try screen.resize(rows: 2, from: one).state
    #expect(back.board.rows == full.board.rows)
    #expect(try back.lineStart(row: 0, prefixLength: 2) == .unknown)
    #expect(try back.lineStart(row: 1, prefixLength: 2) == .unknown)
    #expect(try back.lineEnding(row: 1, prefixLength: 1) == .printed(68))
    #expect(try full.lineEnding(row: 0, prefixLength: 2) == .screenWrap)
}

@Test func clippingThePrintingCursorDoesNotWrapOrCloseANewRow() throws {
    let (screen, full) = try fixture("A\r\nB\u{1b}[HAX")
    #expect(full.wrapPending)
    let one = try screen.resize(rows: 1, from: full).state
    #expect(!one.wrapPending && one.row == 0 && one.column == 1)
    let put = try screen.feed([89], from: one)
    #expect(put.edits.count == 1)
    #expect(try saved(put.state) == "AX\nBY\n")
    #expect(try put.state.lineEnding(row: 0, prefixLength: 1) == .unknown)
    let back = try screen.resize(rows: 2, from: one).state
    let closed = try screen.feed([10], from: back).state
    #expect(try closed.lineEnding(row: 0, prefixLength: 1) == .unknown)
}

@Test func interruptedReportsPreserveReplyOrderAndPendingWrap() throws {
    let (screen, full) = try fixture("ABCD", limit: 2)
    let prefix = Array("\u{1b}[".utf8)
    for cut in 0...prefix.count {
        let part = try screen.feed(Array(prefix[..<cut]), from: full).state
        let parsed = try screen.feed(Array(prefix[cut...]), from: part).state
        let one = try screen.resize(rows: 1, from: parsed)
        #expect(one.state.wrapPending)
        let step = try screen.feed(Array("6n\u{1b}[6nE".utf8), from: one.state)
        let reply = StreamEvent.reply(Array("\u{1b}[1;2R".utf8))
        #expect(step.events.prefix(2) == [reply, reply])
        #expect(step.edits.map(\.operation) == [.deleteTopRow, .put(row: 0, column: 0, byte: 69)])
        #expect(try saved(step.state) == "ABCDE\n")
        #expect(try saved(full) == "ABCD\n")
    }
}

@Test func addressCompletionUsesTheCurrentHeightAndLeavesParentsUsable() throws {
    let (screen, full) = try fixture("A")
    let address = Array("\u{1b}[3;2H".utf8)
    for split in 1..<address.count {
        let partial = try screen.feed(Array(address[..<split]), from: full).state
        let tail = Array(address[split...]) + [90]
        #expect(throws: StreamError.invalidByte(offset: address.count - split - 1, byte: 72)) {
            try screen.feed(tail, from: partial)
        }
        let grown = try screen.resize(rows: 3, from: partial)
        let next = try screen.feed(tail, from: grown.state)
        #expect(try saved(next.state) == "A\n\n Z\n")
        #expect(next.state.board.at.node == grown.state.board.at.node + 1)
    }
}

@Test func widthHeightAndPrintAreOrderedActions() throws {
    let (screen, full) = try fixture("ABCD", limit: 0)
    let narrow = try screen.resize(columns: 1, from: full)
    let short = try screen.resize(rows: 1, from: full)
    let wide = try screen.resize(columns: 4, from: full)
    let shortWide = try screen.resize(columns: 4, from: short.state)
    let wideShort = try screen.resize(rows: 1, from: wide.state)
    #expect(try saved(narrow.state) == "CD\n")
    #expect(try saved(short.state) == "CD\n")
    #expect(try saved(wide.state) == "ABCD\n\n")
    #expect(try saved(shortWide.state) == "CD\n")
    #expect(try saved(wideShort.state) == "ABCD\n")
    let after = try screen.feed([69], from: wideShort.state)
    #expect(try saved(after.state) == "E\n")
    let before = try screen.feed([69], from: full)
    let first = try screen.resize(columns: 4, from: before.state)
    #expect(try saved(first.state) == "CDE\n\n")
    #expect(try saved(screen.resize(rows: 1, from: first.state).state) == "CDE\n")
}

@Test func heightShiftsEveryWatchFragmentAndValidatesSiblings() throws {
    let screen = try Screen(rows: [Array("    ".utf8)])
    let start = try screen.stream(scrollbackLimit: 1)
    let parent = try screen.feed(Array("ABCD".utf8), from: start).state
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
