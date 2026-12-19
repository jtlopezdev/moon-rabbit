// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

/// Keep origin tags instead of matching text. Even writing the same byte
/// removes a tag. This oracle has no concept of a watch or edit path.
private struct Origins {
    var cells = [0, 1, 2, 3, 4, 5]

    mutating func apply(_ digit: Int) {
        switch digit {
        case 0..<12: cells[digit / 2] = -1
        case 12: cells[0...2] = [-1, -1, -1]
        case 13: cells[3...5] = [-1, -1, -1]
        default: cells = Array(cells[3...5]) + [-1, -1, -1]
        }
    }
}

private let operations: [ScreenOperation] =
    (0..<6).flatMap { cell in
        [UInt8(66), 88].map { byte in
            ScreenOperation.put(row: cell / 3, column: cell % 3, byte: byte)
        }
    } + [.erase(row: 0), .erase(row: 1), .deleteTopRow]

@Test func allShortHistoriesRetainTheirFirstExplanation() throws {
    let screen = try Screen(rows: [Array("ABC".utf8), Array("ABC".utf8)])
    let bottom = try screen.initial.watch(row: 1, columns: 0..<3)
    var totals = [0, 0, 0]

    func visit(_ board: Board, _ origins: Origins, _ path: [Edit], firstLoss: Edit?) throws {
        let expected: Continuity
        if let firstLoss {
            totals[2] += 1
            expected = .lost(by: firstLoss)
        } else {
            let row = try #require(origins.cells.firstIndex(of: 3)) / 3
            totals[row] += 1
            expected = .live(try board.watch(row: row, columns: 0..<3))
        }
        checkContinuity(of: bottom, to: board.at, via: path, expecting: expected)

        guard path.count < 3 else { return }
        for (digit, operation) in operations.enumerated() {
            let (child, edit) = try screen.apply(operation, to: board)
            var next = origins
            next.apply(digit)
            let destroyed = !(3...5).allSatisfy(next.cells.contains)
            try visit(child, next, path + [edit], firstLoss: firstLoss ?? (destroyed ? edit : nil))
        }
    }

    try visit(screen.initial, Origins(), [], firstLoss: nil)
    #expect(totals == [162, 400, 3054])
}

private func checkContinuity(
    of bottom: Watch, to target: Cut, via path: [Edit], expecting expected: Continuity
) {
    #expect(bottom.follow(to: target, via: path) == expected)

    for split in path.indices.dropFirst() {
        let prefix = bottom.follow(to: path[split].from, via: Array(path[..<split]))
        if case .live(let moved) = prefix {
            #expect(moved.follow(to: target, via: Array(path[split...])) == expected)
        } else {
            #expect(prefix == expected)
        }
    }
}
