// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

private let home = "\u{1b}[H"
private let query = "\u{1b}[6n"
private let reply = StreamEvent.reply(Array("\u{1b}[2;2R".utf8))

// Restore the same cursor on every branch. Neither the grid nor the next
// cursor report distinguishes a broken export join from a replaced write.
@Test func branchOrderAndInspectionPreserveIndependentEvidence() throws {
    for actions in [["", "\n", "A"], ["A", "\n", ""]] {
        let screen = try Screen(rows: Array(repeating: Array("    ".utf8), count: 2))
        let start = try screen.stream(scrollbackLimit: 1)
        let parent = try screen.feed(Array("AAAAI".utf8), from: start).state
        let watch = try parent.board.watch(row: 0, columns: 0..<1)
        for action in actions {
            let input = home + action + "\u{1b}[2;2H"
            let branch = try screen.feed(Array(input.utf8), from: parent)
            #expect(branch.state.board.rows == parent.board.rows)
            #expect(branch.events.count == (action == "A" ? 1 : 0))
            let continued = try checkContinuation(screen, branch, action: action)
            for _ in 0..<2 {
                try inspect(branch, watch: watch, action: action)
            }
            let repeated = try checkContinuation(screen, branch, action: action)
            #expect(repeated.board.at != continued.board.at)
        }
        #expect(try parent.scrollbackExport(byteLimit: 6) == Array("AAAAI\n".utf8))
    }
}

private func inspect(_ step: StreamStep, watch: Watch, action: String) throws {
    let state = step.state
    let file = action == "\n" ? "AAAA\nI\n" : "AAAAI\n"
    #expect(throws: ScrollbackError.exceedsLimit) {
        try state.scrollbackExport(byteLimit: file.utf8.count - 1)
    }
    #expect(try state.scrollbackExport(byteLimit: file.utf8.count) == Array(file.utf8))
    let ending = try state.lineEnding(row: 0, prefixLength: 4)
    let fate = watch.follow(to: state.board.at, via: step.edits)
    if action == "A" {
        let repaint = try #require(step.edits.first)
        #expect(ending == .unknown)
        #expect(fate == .lost(by: repaint))
    } else {
        #expect(ending == .screenWrap)
        #expect(fate == .live(watch))
    }
}

private func checkContinuation(_ screen: Screen, _ step: StreamStep, action: String) throws
    -> StreamState
{
    let next = try screen.feed(Array((query + query + "J").utf8), from: step.state)
    let put = try #require(next.edits.first)
    #expect(next.events == [reply, reply, .edit(put)])
    #expect(put.from == step.state.board.at)
    #expect(put.operation == .put(row: 1, column: 1, byte: 74))
    let file = action == "\n" ? "AAAA\nIJ\n" : "AAAAIJ\n"
    #expect(try next.state.scrollbackExport(byteLimit: 8) == Array(file.utf8))
    return next.state
}

@Test func zeroHistoryStillRequiresUnambiguousPositioning() throws {
    let screen = try Screen(rows: [Array("    ".utf8)])
    let bytes = Array("YB A\u{1b}[?69h".utf8)
    let ordinary = try screen.stream(wrap: .delayed)
    let accepted = try screen.feed(bytes + [89], from: ordinary)
    #expect(accepted.state.board.rows == [Array("YB Y".utf8)])
    for limit in [0, 1] {
        let start = try screen.stream(scrollbackLimit: limit)
        for cut in 0...bytes.count {
            let prefix = try screen.feed(Array(bytes[..<cut]), from: start)
            let parent = try screen.feed(Array(bytes[cut...]), from: prefix.state).state
            #expect(throws: StreamError.invalidByte(offset: 0, byte: 89)) {
                try screen.feed([89], from: parent)
            }
            let safe = try screen.feed(Array((home + "Z").utf8), from: parent)
            #expect(safe.edits.first?.to.node == parent.board.at.node + 1)
            #expect(try safe.state.scrollbackExport(byteLimit: 5) == Array("ZB A\n".utf8))
            #expect(try parent.scrollbackExport(byteLimit: 5) == Array("YB A\n".utf8))
        }
    }
}
