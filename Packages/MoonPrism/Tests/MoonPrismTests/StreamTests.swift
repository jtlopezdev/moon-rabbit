// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

private let abc = Array("ABC".utf8)
private let csi: [UInt8] = [27, 91]
private let query = csi + Array("6n".utf8)

@Test func sameBoardDifferentContinuation() throws {
    let screen = try Screen(rows: [abc, abc])
    let start = try screen.stream(row: 1)
    let prefix = try screen.feed(csi, from: start)
    #expect(prefix.events.isEmpty)
    #expect(prefix.state.board.at == start.board.at)

    let delete = try screen.feed([80], from: prefix.state)
    let print = try screen.feed([80], from: start)
    #expect(delete.state.board.rows[1] == Array("BC ".utf8))
    #expect(print.state.board.rows[1] == Array("PBC".utf8))
    #expect(delete.state.board.at != print.state.board.at)
    #expect(start.board.rows[1] == abc)

    let watch = try start.board.watch(row: 1, columns: 1..<3)
    let moved = watch.follow(to: delete.state.board.at, via: delete.edits)
    guard case .live(let next) = moved else {
        Issue.record("BC survives deleting A")
        return
    }
    #expect(next.columns == 0..<2)
    let otherPath = next.follow(to: print.state.board.at, via: print.edits)
    guard case .unknown = otherPath else {
        Issue.record("A sibling cannot supply evidence about this branch")
        return
    }
}

@Test func repeatedRepliesRemainDistinctAndOrderedAmongEdits() throws {
    let screen = try Screen(rows: [abc])
    let start = try screen.stream()
    let requests = query + query
    let step = try screen.feed(requests + [88] + requests + [13, 65], from: start)
    let edits = step.edits
    try #require(edits.count == 2)
    let before = StreamEvent.reply(csi + Array("1;1R".utf8))
    let after = StreamEvent.reply(csi + Array("1;2R".utf8))
    #expect(step.events == [before, before, .edit(edits[0]), after, after, .edit(edits[1])])
    #expect(step.state.board.rows == start.board.rows)
    let watch = try start.board.watch(row: 0, columns: 0..<1)
    #expect(watch.follow(to: step.state.board.at, via: edits) == .lost(by: edits[0]))
}

@Test func rejectedChunkConsumesNoNodes() throws {
    let screen = try Screen(rows: [abc])
    let start = try screen.stream()
    let bad = [88] + query + [255]
    #expect(throws: StreamError.invalidByte(offset: 5, byte: 255)) {
        try screen.feed(bad, from: start)
    }
    let first = try screen.feed([88], from: start)
    #expect(first.state.board.at.node == start.board.at.node + 1)
    let other = try Screen(rows: [abc])
    #expect(throws: ScreenError.foreignScreen) {
        try other.feed([], from: first.state)
    }
    #expect(throws: ScreenError.foreignScreen) {
        try other.feed([255], from: start)
    }
    #expect(throws: ScreenError.invalidAddress) { try screen.stream(row: -1) }
    #expect(throws: ScreenError.invalidAddress) { try screen.stream(column: Int.max) }
}

@Test func decimalAddressesAndBounds() throws {
    let screen = try Screen(rows: Array(repeating: [UInt8](repeating: 32, count: 12), count: 10))
    let start = try screen.stream()
    let step = try screen.feed(csi + Array("10;12HX".utf8) + query, from: start)
    #expect(step.state.board.rows[9][11] == 88)
    #expect(step.events.last == .reply(csi + Array("10;12R".utf8)))
    for suffix in [
        "0;1H", "10;13H", "11;1H", "10;0H", "1;1J", "1;99999999999999999999999H",
        "99999999999999999999999;1H", "2;1H\u{1b}[M", "5n", "3K",
    ] {
        #expect(throws: StreamError.self) {
            try screen.feed(csi + Array(suffix.utf8), from: start)
        }
    }
}

@Test func everyPartitionPreservesAnOrderedStream() throws {
    let raw = csi + [80] + query + [88, 13] + csi + [50, 75]
    let screen = try Screen(rows: [abc])
    let reply = StreamEvent.reply(csi + Array("1;1R".utf8))
    let expected: [ScreenOperation] = [
        .deleteCharacter(row: 0, column: 0), .put(row: 0, column: 0, byte: 88), .erase(row: 0),
    ]
    try checkPartitions(of: raw, on: screen, from: screen.stream()) { state, events, edits, cuts in
        try #require(edits.map(\.operation) == expected, "Cuts \(cuts)")
        #expect(
            events == [.edit(edits[0]), reply, .edit(edits[1]), .edit(edits[2])], "Cuts \(cuts)")
        #expect(state.board.rows == [[32, 32, 32]])
        #expect(state.board.at.depth == 3)
        #expect(state.column == 0)
    }
}

// Every possible next cut branches from the saved continuation, including partial
// input and pending wrap. Feed each shared prefix once and check every complete path.
func checkPartitions(
    of bytes: [UInt8], on screen: Screen, from start: StreamState,
    check: (StreamState, [StreamEvent], [Edit], [Int]) throws -> Void
) throws {
    var checked = Set<[Int]>()
    func visit(_ cuts: [Int], _ state: StreamState, _ events: [StreamEvent], _ edits: [Edit]) throws
    {
        let offset = cuts.last ?? 0
        if offset == bytes.count {
            try check(state, events, edits, cuts)
            checked.insert(cuts)
            return
        }
        for end in (offset + 1)...bytes.count {
            let step = try screen.feed(Array(bytes[offset..<end]), from: state)
            try visit(cuts + [end], step.state, events + step.events, edits + step.edits)
        }
    }
    try visit([], start, [], [])
    #expect(checked.count == 1 << (bytes.count - 1))
}
