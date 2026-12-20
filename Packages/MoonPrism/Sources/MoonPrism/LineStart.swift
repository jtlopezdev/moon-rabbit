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

/// The observed successor of a printed prefix on one row.
public enum LineEnding: Sendable, Equatable {
    /// An uninterrupted print continued in the next column.
    case printed(UInt8)
    /// A line feed followed the print, possibly after a carriage return.
    case lineFeed
    /// The next print crossed the full width of the screen.
    case screenWrap
    /// The next print crossed a narrower right margin.
    case marginWrap
    /// The evidence is insufficient, including when a wrap is still pending.
    case unknown
}

/// A nonempty prefix records consecutive columns written in order since
/// the most recent write at the left edge. No text is retained.
struct PrintedPrefixes: Sendable {
    private enum Edge: Sendable, Equatable {
        case direct, predecessorChanged
        case wrapped(width: Int)
    }

    private struct Prefix: Sendable {
        var length = 0
        // Tracing a beginning tolerates positioning between in-order writes.
        // To establish what came next, require uninterrupted printing as well.
        var uninterrupted = 0
        var edge = Edge.direct
        var closed = false
    }

    // The most recently edited row lives in active. Its array slot is stale
    // until the next row change, so single-byte feeds can share the array.
    private var rows: [Prefix]
    private var current = 0
    private var active = Prefix()
    private var printing = false

    init(height: Int) {
        rows = Array(repeating: Prefix(), count: height)
    }

    private func prefix(at row: Int) -> Prefix {
        row == current ? active : rows[row]
    }

    func start(row: Int, length: Int) -> LineStart {
        var index = row
        var required = length
        while index >= 0 {
            let prefix = prefix(at: index)
            guard prefix.length >= required else { return .unknown }
            switch prefix.edge {
            case .direct: return .visible(row: index)
            case .predecessorChanged: return index == 0 ? .clipped : .unknown
            case .wrapped(let width): required = width
            }
            index -= 1
        }
        return .clipped
    }

    func ending(row: Int, length: Int, cells: [UInt8]) -> LineEnding {
        let source = prefix(at: row)
        if length < source.uninterrupted { return .printed(cells[length]) }
        guard length == source.uninterrupted else { return .unknown }
        if source.closed { return .lineFeed }
        guard row + 1 < rows.count else { return .unknown }
        let next = prefix(at: row + 1)
        guard next.length > 0, next.edge == .wrapped(width: length) else { return .unknown }
        return length == cells.count ? .screenWrap : .marginWrap
    }

    mutating func interrupt() {
        printing = false
    }

    mutating func lineFeed() {
        if printing { active.closed = true }
        interrupt()
    }

    mutating func apply(_ operation: ScreenOperation, wrapWidth: Int?) {
        switch operation {
        case .put(let row, let column, _):
            selectForEdit(row)
            write(column: column, wrapWidth: wrapWidth)
        case .deleteCharacter(let row, let column):
            selectForEdit(row)
            active.length = min(active.length, column)
            active.uninterrupted = min(active.uninterrupted, column)
        case .erase(let row):
            selectForEdit(row)
            active = Prefix()
        case .deleteTopRow:
            removeTopRow()
        case .reflow(let layout):
            resize(layout)
        }
    }

    private mutating func resize(_ layout: Reflow) {
        // Rewrapping creates boundaries with no evidence of a print there.
        guard case .shift(let offset) = layout.movement else {
            self = PrintedPrefixes(height: layout.rows)
            return
        }
        // A vertical move keeps existing evidence on surviving rows. History
        // carries text and joins, but cannot establish a new printed prefix.
        var moved = Array(repeating: Prefix(), count: layout.rows)
        for row in rows.indices where moved.indices.contains(row + offset) {
            moved[row + offset] = prefix(at: row)
        }
        let destination = current + offset
        if !moved.indices.contains(destination) { printing = false }
        current = min(max(0, destination), layout.rows - 1)
        rows = moved
        active = moved[current]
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

    private mutating func write(column: Int, wrapWidth: Int?) {
        if column == 0 {
            let edge = wrapWidth.map { Edge.wrapped(width: $0) } ?? .direct
            active = Prefix(length: 1, uninterrupted: 1, edge: edge)
            printing = true
            return
        }
        // A partial repaint cannot claim the untouched suffix.
        if column <= active.length { active.length = column + 1 }
        printing = printing && column == active.uninterrupted
        active.uninterrupted = printing ? column + 1 : min(active.uninterrupted, column)
    }

    private mutating func selectForEdit(_ row: Int) {
        if current != row {
            rows[current] = active
            current = row
            active = rows[row]
        }
        active.closed = false
        // Break the join, but keep the fact that this write crossed the edge.
        // If its predecessor drops off the board, we still know it was clipped.
        if row + 1 < rows.count, case .wrapped = rows[row + 1].edge {
            rows[row + 1].edge = .predecessorChanged
        }
    }
}
