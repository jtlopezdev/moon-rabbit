// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import Testing

@testable import MoonPrism

struct ScreenTests {
    @Test func validatesRectangleAndAlphabet() throws {
        for rows: [[UInt8]] in [[], [[]], [[32, 33], [33]]] {
            #expect(throws: ScreenError.invalidShape) { try Screen(rows: rows) }
        }
        for byte: UInt8 in [0, 31, 127, 255] {
            #expect(throws: ScreenError.invalidByte) { try Screen(rows: [[byte]]) }
        }
        let initial = try Screen(rows: [[32, 126]]).initial
        #expect(initial.rowCount == 1)
        #expect(initial.columnCount == 2)
        #expect(initial.at.node == 0)
        #expect(initial.at.depth == 0)
    }

    @Test func preservesParentAndGivesIdenticalSiblingsDifferentCuts() throws {
        let owner = try Screen(rows: [Array("A".utf8)])
        let start = owner.initial
        let erased = try owner.apply(.erase(row: 0), to: start)
        let sibling = try owner.apply(.erase(row: 0), to: start)
        let deleted = try owner.apply(.deleteTopRow, to: erased.board)
        #expect(start.rows == [[65]])
        #expect(erased.board.rows == [[32]])
        #expect(sibling.board.rows == erased.board.rows)
        #expect(deleted.board.rows == erased.board.rows)
        #expect(erased.edit.from == start.at)
        #expect(erased.edit.to == erased.board.at)
        #expect(erased.edit.operation == .erase(row: 0))
        #expect(sibling.edit.to != erased.edit.to)
        #expect([erased, sibling, deleted].map { $0.board.at.depth } == [1, 1, 2])
        #expect([erased, sibling, deleted].map { $0.board.at.node } == [1, 2, 3])
    }

    @Test func malformedBatchConsumesNoIdentity() throws {
        let owner = try Screen(rows: [[65]])
        let before = owner.initial
        let operation = ScreenOperation.put(row: 0, column: 0, byte: 66)
        for invalid: ScreenOperation in [
            .put(row: 1, column: 0, byte: 66), .put(row: 0, column: -1, byte: 66),
            .deleteCharacter(row: -1, column: 0), .deleteCharacter(row: 0, column: 1),
            .erase(row: .max),
        ] {
            #expect(throws: ScreenError.invalidAddress) {
                try owner.apply([operation, invalid], to: before)
            }
        }
        #expect(throws: ScreenError.invalidByte) {
            try owner.apply(.put(row: 0, column: 0, byte: 127), to: before)
        }
        let foreign = try Screen(rows: before.rows).initial
        #expect(foreign.at != before.at)
        #expect(throws: ScreenError.foreignScreen) { try owner.apply([], to: foreign) }
        #expect(throws: ScreenError.foreignScreen) { try owner.apply(operation, to: foreign) }
        let result = try owner.apply(operation, to: before)
        #expect(result.board.at.node == 1)
        #expect(result.board.rows == [[66]])
        #expect(before.rows == [[65]])
    }

    @Test func shiftsRowsAndCharactersWithoutWrapping() throws {
        let before = ["abcd", "efgh", "ijkl"].map { Array($0.utf8) }
        let owner = try Screen(rows: before)
        let (board, edits) = try owner.apply(
            [
                .deleteTopRow, .deleteCharacter(row: 0, column: 1),
                .deleteCharacter(row: 1, column: 3), .put(row: 2, column: 0, byte: 90),
            ], to: owner.initial)
        #expect(board.rows == ["egh ", "ijk ", "Z   "].map { Array($0.utf8) })
        #expect(edits.map(\.to.node) == [1, 2, 3, 4])
        #expect(owner.initial.rows == before)
    }
}

@Test func pendingScrollsReleaseEvictedShapesBeforeCommit() throws {
    let screen = try Screen(rows: [Array(repeating: 32, count: 65535)])
    for limit in [0, 1, 2] {
        var recording = Scrollback(board: screen.initial, limit: limit)
        var departures = RowDepartures()
        for column in [0, 1, 2, 3] {
            recording.apply(
                .put(row: 0, column: column, byte: 65), removal: .explicitDeletion,
                departures: &departures)
            recording.apply(.deleteTopRow, removal: .automaticScroll, departures: &departures)
            let shapes = departures.slots.compactMap { $0 }
            let expected = Array((1...(column + 1)).suffix(limit))
            #expect(shapes.map(\.length) == expected)
            for shape in shapes {
                #expect(shape.mask?.count == (shape.length > 1 ? shape.length : nil))
            }
            recording.apply(.deleteTopRow, removal: .explicitDeletion, departures: &departures)
        }
        #expect(departures.slots.count == 8)
        #expect(
            departures.slots.enumerated().allSatisfy {
                $0.offset.isMultiple(of: 2) || $0.element == nil
            })
    }
}
