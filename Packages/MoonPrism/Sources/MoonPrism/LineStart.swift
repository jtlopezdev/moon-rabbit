// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// Evidence for the beginning of a printed prefix, independent of its spelling.
public enum LineStart: Sendable, Equatable {
    /// The prefix can be traced to a write at column zero on this visible row.
    case visible(row: Int)
    /// A delayed wrap leads past the top of the board.
    case clipped
    /// The available writes do not establish a continuous prefix.
    case unknown
}

/// A nonempty prefix records consecutive columns written in order since
/// the most recent write at the left edge. No text is retained.
struct PrintedPrefixes: Sendable {
    private enum Edge: Sendable {
        case direct, wrapped, predecessorChanged
    }

    private struct Prefix: Sendable {
        var length = 0
        var edge = Edge.direct
    }

    // The most recently edited row lives in active. Its array slot is stale
    // until the next row change, so single-byte feeds can share the array.
    private var rows: [Prefix]
    private var current = 0
    private var active = Prefix()

    init(height: Int) {
        rows = Array(repeating: Prefix(), count: height)
    }

    func start(row: Int, length: Int, width: Int) -> LineStart {
        var index = row
        var required = length
        while index >= 0 {
            let prefix = index == current ? active : rows[index]
            guard prefix.length >= required else { return .unknown }
            if prefix.edge == .direct { return .visible(row: index) }
            if index > 0, prefix.edge == .predecessorChanged { return .unknown }
            index -= 1
            required = width
        }
        return .clipped
    }

    mutating func apply(_ operation: ScreenOperation, wrapped: Bool) {
        switch operation {
        case .put(let row, let column, _):
            selectForEdit(row)
            write(column: column, wrapped: wrapped)
        case .deleteCharacter(let row, let column):
            selectForEdit(row)
            active.length = min(active.length, column)
        case .erase(let row):
            selectForEdit(row)
            active = Prefix()
        case .deleteTopRow:
            removeTopRow()
        }
    }

    private mutating func removeTopRow() {
        rows.removeFirst()
        rows.append(Prefix())
        if current == 0 {
            active = rows[0]
        } else {
            current -= 1
        }
    }

    private mutating func write(column: Int, wrapped: Bool) {
        if column == 0 {
            active = Prefix(length: 1, edge: wrapped ? .wrapped : .direct)
        } else if column <= active.length {
            // A partial repaint cannot claim the untouched suffix.
            active.length = column + 1
        }
    }

    private mutating func selectForEdit(_ row: Int) {
        if current != row {
            rows[current] = active
            current = row
            active = rows[row]
        }
        // Break the join, but keep the fact that this write crossed the edge.
        // If its predecessor drops off the board, we still know it was clipped.
        if row + 1 < rows.count, rows[row + 1].edge == .wrapped {
            rows[row + 1].edge = .predecessorChanged
        }
    }
}
