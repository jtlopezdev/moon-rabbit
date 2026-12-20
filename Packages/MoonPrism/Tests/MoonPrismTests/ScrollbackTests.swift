// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

private let home = "\u{1B}[H"
private let deleteTop = "\u{1B}[M"
private let deleteCell = "\u{1B}[P"
private let erase = "\u{1B}[2K"
private let narrow = "\u{1B}[?69h\u{1B}[1;4s"
private let reset = "\u{1B}[?69l"

private func blankScreen(_ width: Int = 4, _ height: Int = 2) throws -> Screen {
    try Screen(rows: Array(repeating: Array(repeating: 32, count: width), count: height))
}

private func expectBytes(_ state: StreamState, _ expected: String) throws {
    let bytes = Array(expected.utf8)
    #expect(try state.scrollbackExport(byteLimit: .max) == bytes)
    #expect(try state.scrollbackExport(byteLimit: bytes.count) == bytes)
    if !bytes.isEmpty {
        #expect(throws: ScrollbackError.exceedsLimit) {
            try state.scrollbackExport(byteLimit: bytes.count - 1)
        }
    }
}

@Test func exportSeparatesUnwrittenPaddingFromPrintedSpaces() throws {
    let screen = try blankScreen(2, 1)
    let start = try screen.stream(scrollbackLimit: 0)
    let gap = try screen.feed(Array(("\u{1B}[1;2HA" + deleteCell).utf8), from: start)
    let space = try screen.feed(Array((" A" + deleteCell).utf8), from: start)
    #expect(gap.state.board.rows == space.state.board.rows)
    try expectBytes(start, "")
    try expectBytes(gap.state, "")
    try expectBytes(space.state, " \n")
    let shifted = "\u{1B}[1;2HA" + home + deleteCell
    try expectBytes(screen.feed(Array(shifted.utf8), from: start).state, "A\n")
    let wide = try blankScreen(6, 3)
    let seed = try wide.stream(scrollbackLimit: .max)
    try expectBytes(seed, "\n\n\n")
    let text = try wide.feed(Array("A\u{1B}[1;4HB ".utf8), from: seed)
    try expectBytes(text.state, "A  B \n\n\n")
}

@Test func exportDistinguishesAutomaticScrollAndExplicitRemoval() throws {
    let screen = try blankScreen()
    let seed = try screen.stream(scrollbackLimit: 1)
    let prefix = try screen.feed(Array("A\r\nB".utf8), from: seed).state
    let scroll = try screen.feed(Array("\r\nC".utf8), from: prefix)
    let delete = try screen.feed(Array((home + deleteTop + "\u{1B}[2;1HC").utf8), from: prefix)
    #expect(scroll.state.board.rows == delete.state.board.rows)
    #expect(scroll.edits.map(\.operation) == delete.edits.map(\.operation))
    try expectBytes(scroll.state, "A\nB\nC\n")
    try expectBytes(delete.state, "B\nC\n")
    try expectBytes(prefix, "A\nB\n")
    let next = try screen.feed(Array("\r\nD\r\nE".utf8), from: scroll.state)
    try expectBytes(next.state, "C\nD\nE\n")
    try expectBytes(scroll.state, "A\nB\nC\n")
}

@Test func mixedRemovalsPreserveEditOrderAndOnlyRetainScrolledRows() throws {
    let screen = try blankScreen(2, 2)
    let recording = try screen.stream(scrollbackLimit: 2)
    let plain = try screen.stream(wrap: .delayed)
    let prefix = "X\r\nA\r\nB\r\nC" + home + deleteTop
    let input = Array((prefix + "\u{1B}[2;1HD\r\nE\u{1B}[6n").utf8)
    let step = try screen.feed(input, from: recording)
    let control = try screen.feed(input, from: plain)
    #expect(step.state.board.rows == control.state.board.rows)
    #expect(step.edits.map(\.operation) == control.edits.map(\.operation))
    #expect(step.edits.last?.to != control.edits.last?.to)
    #expect(step.events.last == .reply(Array("\u{1B}[2;2R".utf8)))
    #expect(step.events.last == control.events.last)
    try expectBytes(step.state, "A\nC\nD\nE\n")
    var split = recording
    for byte in input { split = try screen.feed([byte], from: split).state }
    try expectBytes(split, "A\nC\nD\nE\n")
}

@Test func exportJoinsAreIndependentOfPrintProvenance() throws {
    let screen = try blankScreen()
    let seed = try screen.stream(scrollbackLimit: 1)
    let edge = try screen.feed(Array("AAAAI".utf8), from: seed).state
    let lineFeed = try screen.feed(Array((home + "\n").utf8), from: edge)
    let repaint = try screen.feed(Array((home + "A").utf8), from: edge)
    #expect(lineFeed.events.isEmpty && lineFeed.state.board == edge.board)
    #expect(try lineFeed.state.lineEnding(row: 0, prefixLength: 4) == .screenWrap)
    #expect(try repaint.state.lineEnding(row: 0, prefixLength: 4) == .unknown)
    try expectBytes(lineFeed.state, "AAAA\nI\n")
    try expectBytes(repaint.state, "AAAAI\n")
    try expectBytes(edge, "AAAAI\n")
    for (command, expected) in [
        (deleteCell, "AAAAI\n"),
        (erase, "AAAA\n"), (home + erase, "\nI\n"), (home + deleteCell, "AAA\nI\n"),
    ] {
        try expectBytes(screen.feed(Array(command.utf8), from: edge).state, expected)
    }
}

@Test func exportAfterClippingKeepsOnlyTheRetainedEdges() throws {
    let screen = try blankScreen(2, 2)
    for (limit, expected) in [(0, "EFG\n"), (1, "CDEFG\n"), (2, "ABCDEFG\n")] {
        let seed = try screen.stream(scrollbackLimit: limit)
        let full = try screen.feed(Array("ABCDEFG".utf8), from: seed).state
        try expectBytes(full, expected)
        #expect(try full.lineStart(row: 0, prefixLength: 2) == .clipped)
        let deleted = try screen.feed(Array((home + deleteTop).utf8), from: full)
        try expectBytes(deleted.state, ["G\n\n", "CD\nG\n\n", "ABCD\nG\n\n"][limit])
    }
}

@Test func exportSeparatesTheCauseOfAContinuation() throws {
    let screen = try blankScreen(8, 2)
    let seed = try screen.stream(scrollbackLimit: 2)
    let inset = "\u{1B}[1;5HEFGH" + narrow + home + "AAAAI"
    for (input, expected) in [
        ("AAAAEFGHI", "AAAAEFGHI\n"), ("AAAAEFGH\r\nI", "AAAAEFGH\nI\n"),
        (inset, "AAAAEFGH\nI\n"),
    ] {
        let bytes = Array((input + reset + home).utf8)
        for split in 0...bytes.count {
            let part = try screen.feed(Array(bytes.prefix(split)), from: seed)
            let result = try screen.feed(Array(bytes.dropFirst(split)), from: part.state)
            try expectBytes(result.state, expected)
        }
    }
}

@Test func exportRequiresExplicitEvidenceAndRejectsInvalidLimits() throws {
    let screen = try blankScreen()
    #expect(throws: ScrollbackError.notRecorded) {
        try screen.stream().scrollbackExport(byteLimit: .max)
    }
    #expect(throws: ScrollbackError.invalidLimit) { try screen.stream(scrollbackLimit: -1) }
    #expect(throws: ScrollbackError.invalidLimit) {
        try screen.stream(scrollbackLimit: 1).scrollbackExport(byteLimit: .min)
    }
    #expect(throws: ScrollbackError.requiresBlankScreen) {
        try Screen(rows: [[65]]).stream(scrollbackLimit: 0)
    }
}

@Test func exportRefusesAmbiguousMarginMotionsUntilAddressed() throws {
    let screen = try blankScreen(8)
    let seed = try screen.stream(scrollbackLimit: 2)
    for initBytes in [
        "X" + narrow, "X" + narrow + reset, "12345678" + reset, narrow + home + "1234" + reset,
    ] {
        let branch = try screen.feed(Array(initBytes.utf8), from: seed).state
        let pending = try branch.scrollbackExport(byteLimit: 100)
        for suffix in ["X", "\r", "\n", "\u{1B}[6n", erase] {
            #expect(throws: StreamError.self) {
                try screen.feed(Array(suffix.utf8), from: branch)
            }
        }
        let safe = try screen.feed(Array((home + "Z").utf8), from: branch).state
        #expect(try safe.scrollbackExport(byteLimit: 100).first == 90)
        #expect(try branch.scrollbackExport(byteLimit: 100) == pending)
    }
}

@Test func rejectedChunkCannotEvictHistoryOrConsumeEdits() throws {
    let screen = try blankScreen(2, 1)
    let seed = try screen.stream(scrollbackLimit: 1)
    let pending = try screen.feed(Array("ABCD\u{1B}[".utf8), from: seed).state
    try expectBytes(pending, "ABCD\n")
    #expect(throws: ScrollbackError.exceedsLimit) {
        try pending.scrollbackExport(byteLimit: 3)
    }
    #expect(throws: StreamError.invalidByte(offset: 6, byte: 255)) {
        try screen.feed(Array("6nEFGH".utf8) + [255], from: pending)
    }
    let child = try screen.feed(Array("6n6".utf8), from: pending)
    #expect(child.events.first == .reply(Array("\u{1B}[1;2R".utf8)))
    #expect(child.edits.first?.to.node == pending.board.at.node + 1)
    try expectBytes(child.state, "CD6\n")
    try expectBytes(pending, "ABCD\n")
}

@Test func historyCapacityRetainsTheNewestPhysicalRowsAcrossBranches() throws {
    let screen = try blankScreen(8, 1)
    let lines = (0..<531).map { "\($0) " }
    let input = Array((lines.joined(separator: "\r\n") + "\r\n").utf8)
    for limit in [1, 127, 128, 129, 260, 600, Int.max] {
        let seed = try screen.stream(scrollbackLimit: limit)
        let saved = try screen.feed(input, from: seed).state
        let retained = lines.suffix(limit)
        let expected = retained.joined(separator: "\n") + "\n\n"
        try expectBytes(saved, expected)
        let branch = try screen.feed(Array("X\r\n".utf8), from: saved)
        let changed = (lines + ["X"]).suffix(limit).joined(separator: "\n") + "\n\n"
        try expectBytes(branch.state, changed)
        try expectBytes(saved, expected)
    }
}
