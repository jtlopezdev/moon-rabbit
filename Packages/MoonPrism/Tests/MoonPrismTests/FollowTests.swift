// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

struct FollowTests {
    @Test func requiresNonemptyInBoundsSpan() throws {
        let start = try Screen(rows: [[32, 33]]).initial
        for range in [0..<0, -1..<1, 1..<3, Int.min..<Int.max] {
            #expect(throws: ScreenError.invalidAddress) { try start.watch(row: 0, columns: range) }
        }
        for row in [-1, 1] {
            #expect(throws: ScreenError.invalidAddress) {
                try start.watch(row: row, columns: 0..<1)
            }
        }
    }

    @Test func identicalRowsAndDepthCannotJoinSiblingHistories() throws {
        let owner = try Screen(rows: [Array("ABC".utf8), Array("ABC".utf8)])
        let start = owner.initial
        let bottom = try start.watch(row: 1, columns: 0..<3)
        let (moved, move) = try owner.apply(.deleteTopRow, to: start)
        let (erased, erase) = try owner.apply(.erase(row: 1), to: start)
        #expect(moved.rows == erased.rows)
        #expect(moved.at.depth == erased.at.depth)
        let top = try moved.watch(row: 0, columns: 0..<3)
        #expect(bottom.follow(to: moved.at, via: [move]) == .live(top))
        #expect(bottom.follow(to: erased.at, via: [erase]) == .lost(by: erase))

        let next = try owner.apply(.erase(row: 1), to: erased)
        #expect(
            top.follow(to: next.board.at, via: [next.edit])
                == .unknown(from: moved.at, to: erased.at))
        #expect(top.follow(to: moved.at, via: [move]) == .unknown(from: moved.at, to: start.at))
    }

    @Test func lossRequiresCompleteCoverageAndReportsFirstDestructiveEdit() throws {
        let owner = try Screen(rows: [[65]])
        let start = owner.initial
        let early = try start.watch(row: 0, columns: 0..<1)
        let (changed, replace) = try owner.apply(.put(row: 0, column: 0, byte: 66), to: start)
        let (restored, restore) = try owner.apply(.put(row: 0, column: 0, byte: 65), to: changed)
        let late = try restored.watch(row: 0, columns: 0..<1)
        #expect(restored.rows == start.rows)
        #expect(early.follow(to: restored.at, via: [replace, restore]) == .lost(by: replace))
        #expect(late.follow(to: restored.at, via: []) == .live(late))
        #expect(
            early.follow(to: restored.at, via: [replace])
                == .unknown(from: changed.at, to: restored.at))
        #expect(
            early.follow(to: restored.at, via: [restore])
                == .unknown(from: start.at, to: changed.at))
        let repaint = try owner.apply(restore.operation, to: restored)
        #expect(late.follow(to: repaint.board.at, via: [repaint.edit]) == .lost(by: repaint.edit))

        let other = try Screen(rows: start.rows)
        let foreign = try other.apply(replace.operation, to: other.initial)
        #expect(
            early.follow(to: foreign.board.at, via: [foreign.edit])
                == .unknown(from: start.at, to: other.initial.at))
    }

    @Test func tracksBothAxesAndReusesMovedCoordinates() throws {
        let owner = try Screen(rows: Array(repeating: Array("ABCDE".utf8), count: 3))
        let start = owner.initial
        let original = try start.watch(row: 2, columns: 2..<4)
        let (other, deletion) = try owner.apply(.deleteCharacter(row: 1, column: 1), to: start)
        let unchanged = try other.watch(row: 2, columns: 2..<4)
        #expect(original.follow(to: other.at, via: [deletion]) == .live(unchanged))

        let (first, move) = try owner.apply(.deleteTopRow, to: start)
        let (second, shift) = try owner.apply(.deleteCharacter(row: 1, column: 1), to: first)
        let (third, outside) = try owner.apply(.deleteCharacter(row: 1, column: 3), to: second)
        let expected = try third.watch(row: 1, columns: 1..<3)
        let path = [move, shift, outside]
        #expect(original.follow(to: third.at, via: path) == .live(expected))
        for op: ScreenOperation in [
            .deleteCharacter(row: 1, column: 1), .put(row: 1, column: 2, byte: 68),
        ] {
            let (result, loss) = try owner.apply(op, to: third)
            #expect(expected.follow(to: result.at, via: [loss]) == .lost(by: loss))
            #expect(original.follow(to: result.at, via: path + [loss]) == .lost(by: loss))
        }
    }
}
