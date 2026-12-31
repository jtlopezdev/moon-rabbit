// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

private let home = "\u{1b}[H"
private let query = "\u{1b}[6n"

@Test func movingTheCursorCannotDecideWhichLettersSurvive() throws {
    for word in ["ABCDEFG", "ABXYZZG"] {
        let (screen, start) = try transcript(6, 3, history: 2)
        let parent = try screen.feed(word, from: start).state
        for row in [2, 3] {
            let address = Array("\u{1b}[\(row);2H".utf8)
            let placed = try screen.feed(address, from: parent).state
            let narrow = try screen.resize(columns: 2, from: placed).state
            let lastPair = Array(word.utf8.dropFirst(4).prefix(2))
            #expect(narrow.board.rows == [lastPair, [71, 32], [32, 32]])
            #expect(narrow.row == row - 1 && narrow.column == 1)
            try narrow.checked(.text(100, word + "\n\n"))
            let restored = try screen.resize(columns: 6, from: narrow).state
            #expect(restored.board.rows == parent.board.rows)
            try restored.checked(.text(100, word + "\n\n"))
            try parent.checked(.text(100, word + "\n\n"))
        }
    }
}

@Test func erasingTheOnlySuccessorOfAGapLeavesNoPhantomSpaces() throws {
    let (screen, start) = try transcript(4, 2, history: 8)
    for (text, expected, firstRow) in [("A\u{1b}[1;4HX", "A\n\n", "A"), ("A  X", "A \n\n", " ")] {
        let parent = try screen.feed(text, from: start).state
        let narrow = try screen.resize(columns: 2, from: parent).state
        try narrow.checked(.text(100, "A  X\n\n"))
        let intact = try screen.resize(columns: 4, from: narrow).state
        #expect(intact.board.rows == parent.board.rows)
        try intact.checked(.text(100, "A  X\n\n"))
        var current = try screen.feed(home + "\u{1b}[2K", from: narrow).state
        try current.checked(.text(100, expected))
        let single = try screen.resize(columns: 1, from: current).state
        #expect(single.board.rows[0] == Array(firstRow.utf8))
        current = try screen.resize(columns: 4, from: current).state
        try current.checked(.text(100, expected))
        #expect(current.column == 2)
        try screen.feed([89], from: current).state.checked(.text(100, "A Y\n\n"))
        for width in [8, 16, 3, 2, 4] {
            current = try screen.resize(columns: width, from: current).state
            try current.checked(.text(100, expected))
        }
    }
}

@Test func aWholeRowOfGapsInHistoryDependsOnTheNextPrintedCell() throws {
    let (screen, full) = try transcript(4, 1, history: 1, after: "\u{1b}[1;4HX")
    let narrow = try screen.resize(columns: 2, from: full).state.checked(.text(5, "   X\n"))
    try screen.feed("\u{1b}[2K", from: narrow).state.checked(.text(0, ""))
}

@Test func resizeRejectsMissingEvidenceAndNeverConsumesAnIdentityOnFailure() throws {
    let (screen, start) = try transcript(4, 3, history: 0)
    let other = try blank(4, 3)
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
    let (screen, start) = try transcript(4, 1, history: 2)
    let bytes = Array("ABCD\u{1b}[".utf8)
    for cut in 0...bytes.count {
        let part = try screen.feed(Array(bytes[..<cut]), from: start).state
        let full = try screen.feed(Array(bytes[cut...]), from: part).state
        let narrow = try screen.resize(columns: 2, from: full).state
        #expect(narrow.wrapPending && narrow.column == 1)
        let wide = try screen.resize(columns: 5, from: narrow).state
        #expect(!wide.wrapPending && wide.column == 4)
        for (state, position) in [(narrow, 2), (wide, 5)] {
            let step = try screen.feed("6n" + query + "E", from: state)
            let reply = StreamEvent.cursor(1, position)
            #expect(step.events.prefix(2) == [reply, reply])
            try step.state.checked(.text(100, "ABCDE\n"))
            try state.checked(.text(100, "ABCD\n"))
        }
    }
}

@Test func reflowPreservesHardBoundariesAndRejectsUnsettledMargins() throws {
    let (screen, start) = try transcript(8, 2, history: 4)
    let change = "\u{1b}[?69h\u{1b}[1;4s"
    let reset = "\u{1b}[?69l"
    let prefix = try screen.feed("\u{1b}[1;5HEFGH" + change, from: start).state
    let inset = try screen.feed(home + "AAAAI", from: prefix).state
    #expect(throws: ResizeError.activeMargins) { try screen.resize(columns: 3, from: inset) }
    let unclear = try screen.feed(reset, from: prefix).state
    #expect(throws: ResizeError.requiresAddress) { try screen.resize(columns: 3, from: unclear) }
    let margin = try screen.feed(reset, from: inset).state
    let hard = try screen.feed("AAAAEFGH\r\nI", from: start).state
    let soft = try screen.feed("AAAAEFGHI", from: start).state
    let split = "AAAAEFGH\nI\n"
    for (state, expected) in [(margin, split), (hard, split), (soft, "AAAAEFGHI\n")] {
        #expect(state.board.rows == margin.board.rows)
        try screen.resize(columns: 3, from: state).state.checked(
            .text(100, expected), .start(0, 1, .unknown), .end(0, 1, .unknown))
    }
}

@Test func evictionDuringReflowIsPhysicalAndCannotBeUndoneByWidening() throws {
    let screen = try blank(4, 1)
    for (limit, text) in [(0, "D"), (1, "CD"), (3, "ABCD"), (Int.max, "ABCD")] {
        let parent = try screen.feed(
            Array("ABCD".utf8), from: screen.stream(scrollbackLimit: limit))
        let narrow = try screen.resize(columns: 1, from: parent.state).state
        #expect(narrow.board.rows == [[68]] && narrow.wrapPending)
        let wide = try screen.resize(columns: 5, from: narrow).state
        try narrow.checked(.text(100, text + "\n"))
        try wide.checked(.text(100, text + "\n"))
        try parent.state.checked(.text(100, "ABCD\n"))
    }
}

@Test func sparseCellsSurviveARoundTripThroughTheHistoryBuffer() throws {
    let (screen, start) = try transcript(3, 2, history: 2)
    let deleteTwo = "\u{1b}[1;3H\u{1b}[P\u{1b}[P"
    for (prefix, expected) in [("\u{1b}[1;3HA", "\nC\n"), ("  A", "  \nC\n")] {
        let text = try screen.feed(prefix + "B\r\nC", from: start).state
        let wide = try screen.resize(columns: 6, from: text).state.checked(.text(100, "  AB\nC\n"))
        try screen.feed(deleteTwo, from: wide).state.checked(.text(100, expected))
    }
}

@Test func unusedResizePaddingCannotEvictTextOrLoseAWatch() throws {
    let (screen, parent) = try transcript(2, 2, history: 0, after: "ABCD")
    let watch = try parent.board.watch(row: 0, columns: 0..<2)
    let wide = try screen.resize(columns: 4, from: parent)
    try wide.state.checked(.text(100, "ABCD\n\n"))
    let addressed = try screen.feed("\u{1b}[2;4H" + query, from: wide.state)
    for state in [wide.state, addressed.state] {
        let back = try screen.resize(columns: 2, from: state)
        #expect(back.state.board.rows == parent.board.rows)
        try back.state.checked(.text(100, "ABCD\n"))
        #expect(back.state.row == 1 && back.state.column == 1)
        #expect(back.state.wrapPending == state.wrapPending)
        let board = back.state.board
        let expected = try board.watch(row: 0, columns: 0..<2)
        #expect(watch.follow(to: board.at, via: wide.edits + back.edits) == .live(expected))
    }
}

@Test func usingResizePaddingMakesItPartOfTheRecording() throws {
    let (screen, full) = try transcript(2, 2, history: 0, after: "ABCD")
    let wide = try screen.resize(columns: 4, from: full).state
    let bottom = "\u{1b}[2;1H"
    for (action, expected) in [
        ("\r\n", "CD\n\n"), (bottom + " ", "CD\n \n"), (bottom + "Z", "CD\nZ\n"),
        (bottom + "\u{1b}[2K", "CD\n\n"), (bottom + "\u{1b}[P", "CD\n\n"),
        ("E", "CDE\n"),
    ] {
        let edited = try screen.feed(action, from: wide).state
        try screen.resize(columns: 2, from: edited).state.checked(.text(100, expected))
    }
    try screen.resize(columns: 2, from: wide).state.checked(.text(100, "ABCD\n"))
}
