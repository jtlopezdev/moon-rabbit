// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

private func fixture(_ text: String = "A\r\nABCDEFGH") throws -> (Screen, StreamState) {
    let screen = try Screen(rows: Array(repeating: Array("        ".utf8), count: 3))
    let state = try screen.feed(Array(text.utf8), from: screen.stream(scrollbackLimit: 8)).state
    return (screen, state)
}

@Test func originalWritesSplitAcrossRowsAndReuniteOnWidening() throws {
    let (screen, start) = try fixture()
    let watch = try start.board.watch(row: 1, columns: 2..<6)
    let narrow = try screen.resize(columns: 4, from: start)
    let board = narrow.state.board
    guard case .live(let split) = watch.follow(to: board.at, via: narrow.edits) else {
        Issue.record("CDEF should survive across the row boundary")
        return
    }
    #expect(split.row == 0 && split.columns == 2..<4)
    #expect(split.spans.map(\.row) == [0, 1])
    #expect(split.spans.map(\.columns) == [2..<4, 0..<2])
    let spelling = split.spans.flatMap { board.rows[$0.row][$0.columns] }
    #expect(spelling == Array("CDEF".utf8))
    let wide = try screen.resize(columns: 8, from: narrow.state)
    let target = wide.state.board.at
    let restored = try wide.state.board.watch(row: 1, columns: 2..<6)
    #expect(split.follow(to: target, via: wide.edits) == .live(restored))
    #expect(watch.follow(to: target, via: narrow.edits + wide.edits) == .live(restored))
    #expect(watch.spans.count == 1)
}

@Test func repaintOfAnyFragmentLosesTheEntireOccurrence() throws {
    let (screen, start) = try fixture()
    let watch = try start.board.watch(row: 1, columns: 2..<6)
    let split = try screen.resize(columns: 4, from: start)
    let sibling = try screen.resize(columns: 4, from: start)
    for command in ["\u{1b}[1;3HC", "\u{1b}[2;2HF", "\u{1b}[2;1H\u{1b}[P"] {
        let repaint = try screen.feed(Array(command.utf8), from: split.state)
        let loss = try #require(repaint.edits.first)
        let restore = try screen.resize(columns: 8, from: repaint.state)
        let path = split.edits + repaint.edits + restore.edits
        #expect(watch.follow(to: restore.state.board.at, via: path) == .lost(by: loss))
        let gap = Continuity.unknown(from: split.state.board.at, to: sibling.state.board.at)
        #expect(watch.follow(to: sibling.state.board.at, via: split.edits) == gap)
        #expect(
            watch.follow(to: split.state.board.at, via: path)
                == .unknown(
                    from: restore.state.board.at, to: split.state.board.at))
    }
}

@Test func fragmentsCanJoinAndSplitInTheSameResize() throws {
    let (screen, start) = try fixture("A\r\nB\r\nABCDEFGH")
    let watch = try start.board.watch(row: 2, columns: 1..<8)
    let three = try screen.resize(columns: 3, from: start)
    let five = try screen.resize(columns: 5, from: three.state)
    let path = three.edits + five.edits
    guard case .live(let moved) = watch.follow(to: five.state.board.at, via: path) else {
        Issue.record("BC, DEF, GH should regroup as BCDE and FGH")
        return
    }
    #expect(moved.spans.map(\.row) == [1, 2])
    #expect(moved.spans.map(\.columns) == [1..<5, 0..<3])
    let scroll = try screen.apply(.deleteTopRow, to: five.state.board)
    let shift = try screen.apply(.deleteCharacter(row: 0, column: 0), to: scroll.board)
    let edits = [scroll.edit, shift.edit]
    guard case .live(let shifted) = moved.follow(to: shift.board.at, via: edits) else {
        Issue.record("The deletion occurs before the first fragment")
        return
    }
    #expect(shifted.spans.map(\.row) == [0, 1])
    #expect(shifted.spans.map(\.columns) == [0..<4, 0..<3])
    #expect(moved.spans.map(\.row) == [1, 2])
}

@Test func everyVisibleLetterKeepsItsOwnWatchAcrossWidthChanges() throws {
    func locate(_ letter: UInt8, in board: Board) throws -> Watch {
        let row = try #require(board.rows.firstIndex { $0.contains(letter) })
        let column = try #require(board.rows[row].firstIndex(of: letter))
        return try board.watch(row: row, columns: column..<(column + 1))
    }

    let (screen, start) = try fixture("A\r\nB\r\nCDEFGHIJ")
    for width in 3...8 {
        let before = try screen.resize(columns: width, from: start).state
        for next in 3...8 {
            let step = try screen.resize(columns: next, from: before)
            // All eight distinct letters fit at every tested width.
            for letter in "CDEFGHIJ".utf8 {
                let watch = try locate(letter, in: before.board)
                let expected = try locate(letter, in: step.state.board)
                #expect(watch.follow(to: expected.at, via: step.edits) == .live(expected))
            }
        }
    }
}

@Test func losingOneFragmentToHistoryEndsFollowingEvenIfTheFileSurvives() throws {
    let (screen, start) = try fixture("ABCDEFGH")
    let narrowed = try screen.resize(columns: 4, from: start)
    let loss = try #require(narrowed.edits.first)
    let widened = try screen.resize(columns: 8, from: narrowed.state)
    let watch = try start.board.watch(row: 0, columns: 2..<6)
    let result = watch.follow(to: widened.state.board.at, via: narrowed.edits + widened.edits)
    #expect(result == .lost(by: loss))
    let tail = try start.board.watch(row: 0, columns: 4..<8)
    let visible = try narrowed.state.board.watch(row: 0, columns: 0..<4)
    #expect(tail.follow(to: visible.at, via: narrowed.edits) == .live(visible))
    for state in [start, narrowed.state, widened.state] {
        #expect(try state.scrollbackExport(byteLimit: 11) == Array("ABCDEFGH\n\n\n".utf8))
    }
}

@Test func paddingHasNoDestinationButAnInteriorGapAndPrintedSpaceDo() throws {
    let (screen, start) = try fixture("A\r\nB\u{1b}[2;4H ")
    let narrower = try screen.resize(columns: 5, from: start)
    let edit = try #require(narrower.edits.first)
    let board = narrower.state.board
    let gap = try start.board.watch(row: 1, columns: 1..<4)
    let expected = try board.watch(row: 1, columns: 1..<4)
    let padding = try start.board.watch(row: 1, columns: 3..<5)
    #expect(gap.follow(to: board.at, via: [edit]) == .live(expected))
    #expect(padding.follow(to: board.at, via: [edit]) == .lost(by: edit))
}
