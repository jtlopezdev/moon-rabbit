// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

private let home = "\u{1b}[H"
private let query = "\u{1b}[6n"

private func blank(_ width: Int, height: Int = 3) throws -> Screen {
    try Screen(rows: Array(repeating: Array(repeating: 32, count: width), count: height))
}

private func saved(_ state: StreamState) throws -> String {
    String(decoding: try state.scrollbackExport(byteLimit: 100), as: UTF8.self)
}

@Test func movingTheCursorCannotDecideWhichLettersSurvive() throws {
    for word in ["ABCDEFG", "ABXYZZG"] {
        let screen = try blank(6)
        let start = try screen.stream(scrollbackLimit: 2)
        let parent = try screen.feed(Array(word.utf8), from: start).state
        for row in [2, 3] {
            let address = Array("\u{1b}[\(row);2H".utf8)
            let placed = try screen.feed(address, from: parent).state
            let narrow = try screen.resize(columns: 2, from: placed).state
            let lastPair = Array(word.utf8.dropFirst(4).prefix(2))
            #expect(narrow.board.rows == [lastPair, [71, 32], [32, 32]])
            #expect(narrow.row == row - 1 && narrow.column == 1)
            #expect(try saved(narrow) == word + "\n\n")
            let restored = try screen.resize(columns: 6, from: narrow).state
            #expect(restored.board.rows == parent.board.rows)
            #expect(try saved(restored) == word + "\n\n")
            #expect(try saved(parent) == word + "\n\n")
        }
    }
}

@Test func erasingTheOnlySuccessorOfAGapLeavesNoPhantomSpaces() throws {
    let screen = try blank(4, height: 2)
    let start = try screen.stream(scrollbackLimit: 8)
    for (text, expected) in [("A\u{1b}[1;4HX", "A\n\n"), ("A  X", "A \n\n")] {
        let parent = try screen.feed(Array(text.utf8), from: start).state
        let narrow = try screen.resize(columns: 2, from: parent).state
        #expect(try saved(narrow) == "A  X\n\n")
        var current = try screen.feed(Array((home + "\u{1b}[2K").utf8), from: narrow).state
        #expect(try saved(current) == expected)
        for width in [4, 8, 16, 3, 2, 4] {
            current = try screen.resize(columns: width, from: current).state
            #expect(try saved(current) == expected)
        }
    }
}

@Test func resizeRejectsMissingEvidenceAndNeverConsumesAnIdentityOnFailure() throws {
    let screen = try blank(4)
    let start = try screen.stream(scrollbackLimit: 0)
    let other = try blank(4)
    #expect(throws: ScreenError.foreignScreen) { try other.resize(columns: 4, from: start) }
    #expect(throws: ScrollbackError.notRecorded) {
        try screen.resize(columns: 2, from: screen.stream())
    }
    for width in [Int.min, 0, 65536, Int.max] {
        #expect(throws: ResizeError.invalidColumns) {
            try screen.resize(columns: width, from: start)
        }
    }
    let same = try screen.resize(columns: 4, from: start)
    #expect(same.events.isEmpty && same.state.board == start.board)
    let step = try screen.resize(columns: 1, from: start)
    let edit = try #require(step.edits.first)
    #expect(step.events == [.edit(edit)])
    #expect(edit.from == start.board.at && edit.to.node == 1 && edit.to.depth == 1)
    #expect(throws: ResizeError.requiresStream) {
        try screen.apply(edit.operation, to: start.board)
    }
    let large = try screen.resize(columns: 65535, from: start)
    #expect(large.state.board.columnCount == 65535 && large.state.board.at.node == 2)
}

@Test func partialReportAndPendingPrintSurviveGeometryChanges() throws {
    let screen = try blank(4, height: 1)
    let start = try screen.stream(scrollbackLimit: 2)
    let bytes = Array("ABCD\u{1b}[".utf8)
    for cut in 0...bytes.count {
        let part = try screen.feed(Array(bytes[..<cut]), from: start).state
        let full = try screen.feed(Array(bytes[cut...]), from: part).state
        let narrow = try screen.resize(columns: 2, from: full).state
        #expect(narrow.wrapPending && narrow.column == 1)
        let wide = try screen.resize(columns: 5, from: narrow).state
        #expect(!wide.wrapPending && wide.column == 4)
        for (state, position) in [(narrow, 2), (wide, 5)] {
            let step = try screen.feed(Array(("6n" + query + "E").utf8), from: state)
            let reply = StreamEvent.reply(Array("\u{1b}[1;\(position)R".utf8))
            #expect(step.events.prefix(2) == [reply, reply])
            #expect(try saved(step.state) == "ABCDE\n")
            #expect(try saved(state) == "ABCD\n")
        }
    }
}

@Test func reflowPreservesHardBoundariesAndRejectsUnsettledMargins() throws {
    let screen = try blank(8, height: 2)
    let start = try screen.stream(scrollbackLimit: 4)
    let change = "\u{1b}[?69h\u{1b}[1;4s"
    let reset = "\u{1b}[?69l"
    let prefix = try screen.feed(Array(("\u{1b}[1;5HEFGH" + change).utf8), from: start).state
    let inset = try screen.feed(Array((home + "AAAAI").utf8), from: prefix).state
    #expect(throws: ResizeError.activeMargins) { try screen.resize(columns: 3, from: inset) }
    let unclear = try screen.feed(Array(reset.utf8), from: prefix).state
    #expect(throws: ResizeError.requiresAddress) { try screen.resize(columns: 3, from: unclear) }
    let margin = try screen.feed(Array(reset.utf8), from: inset).state
    let hard = try screen.feed(Array("AAAAEFGH\r\nI".utf8), from: start).state
    let soft = try screen.feed(Array("AAAAEFGHI".utf8), from: start).state
    let split = "AAAAEFGH\nI\n"
    for (state, expected) in [(margin, split), (hard, split), (soft, "AAAAEFGHI\n")] {
        #expect(state.board.rows == margin.board.rows)
        let resized = try screen.resize(columns: 3, from: state).state
        #expect(try saved(resized) == expected)
        #expect(try resized.lineStart(row: 0, prefixLength: 1) == .unknown)
        #expect(try resized.lineEnding(row: 0, prefixLength: 1) == .unknown)
    }
}

@Test func evictionDuringReflowIsPhysicalAndCannotBeUndoneByWidening() throws {
    let screen = try blank(4, height: 1)
    for (limit, text) in [(0, "D"), (1, "CD"), (3, "ABCD"), (Int.max, "ABCD")] {
        let parent = try screen.feed(
            Array("ABCD".utf8), from: screen.stream(scrollbackLimit: limit))
        let narrow = try screen.resize(columns: 1, from: parent.state).state
        #expect(narrow.board.rows == [[68]] && narrow.wrapPending)
        let wide = try screen.resize(columns: 5, from: narrow).state
        #expect(try saved(narrow) == text + "\n")
        #expect(try saved(wide) == text + "\n")
        #expect(try saved(parent.state) == "ABCD\n")
    }
}

@Test func sparseCellsSurviveARoundTripThroughTheHistoryBuffer() throws {
    let screen = try blank(3, height: 2)
    let start = try screen.stream(scrollbackLimit: 2)
    let deleteTwo = "\u{1b}[1;3H\u{1b}[P\u{1b}[P"
    for (prefix, expected) in [("\u{1b}[1;3HA", "\nC\n"), ("  A", "  \nC\n")] {
        let text = try screen.feed(Array((prefix + "B\r\nC").utf8), from: start).state
        let wide = try screen.resize(columns: 6, from: text).state
        #expect(try saved(wide) == "  AB\nC\n")
        let deleted = try screen.feed(Array(deleteTwo.utf8), from: wide).state
        #expect(try saved(deleted) == expected)
    }
}

@Test func trimmingAnErasedLineDoesNotMoveItsInsertionPoint() throws {
    let screen = try blank(4, height: 2)
    let start = try screen.stream(scrollbackLimit: 8)
    let text = try screen.feed(Array("A\u{1b}[1;4HX".utf8), from: start).state
    let narrow = try screen.resize(columns: 2, from: text).state
    let erased = try screen.feed(Array((home + "\u{1b}[2K").utf8), from: narrow).state
    let wide = try screen.resize(columns: 4, from: erased).state
    #expect(try saved(wide) == "A\n\n")
    #expect(wide.column == 2)
    let typed = try screen.feed([89], from: wide)
    #expect(try saved(typed.state) == "A Y\n\n")
}

@Test func unusedResizePaddingCannotEvictTextOrLoseAWatch() throws {
    let screen = try blank(2, height: 2)
    let seed = try screen.stream(scrollbackLimit: 0)
    let parent = try screen.feed(Array("ABCD".utf8), from: seed).state
    let watch = try parent.board.watch(row: 0, columns: 0..<2)
    let wide = try screen.resize(columns: 4, from: parent)
    #expect(try saved(wide.state) == "ABCD\n\n")
    let addressed = try screen.feed(Array(("\u{1b}[2;4H" + query).utf8), from: wide.state)
    for state in [wide.state, addressed.state] {
        let back = try screen.resize(columns: 2, from: state)
        #expect(back.state.board.rows == parent.board.rows)
        #expect(try saved(back.state) == "ABCD\n")
        #expect(back.state.row == 1 && back.state.column == 1)
        #expect(back.state.wrapPending == state.wrapPending)
        let board = back.state.board
        let expected = try board.watch(row: 0, columns: 0..<2)
        #expect(watch.follow(to: board.at, via: wide.edits + back.edits) == .live(expected))
    }
}

@Test func usingResizePaddingMakesItPartOfTheRecording() throws {
    let screen = try blank(2, height: 2)
    let start = try screen.stream(scrollbackLimit: 0)
    let full = try screen.feed(Array("ABCD".utf8), from: start).state
    let wide = try screen.resize(columns: 4, from: full).state
    let bottom = "\u{1b}[2;1H"
    for (action, expected) in [
        ("\r\n", "CD\n\n"), (bottom + " ", "CD\n \n"), (bottom + "Z", "CD\nZ\n"),
        (bottom + "\u{1b}[2K", "CD\n\n"), (bottom + "\u{1b}[P", "CD\n\n"),
        ("E", "CDE\n"),
    ] {
        let edited = try screen.feed(Array(action.utf8), from: wide).state
        let back = try screen.resize(columns: 2, from: edited).state
        #expect(try saved(back) == expected)
    }
    #expect(try saved(screen.resize(columns: 2, from: wide).state) == "ABCD\n")
}
