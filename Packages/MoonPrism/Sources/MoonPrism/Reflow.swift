// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

public enum ResizeError: Error, Equatable {
    case invalidColumns, activeMargins, requiresAddress, requiresStream
}

/// Coordinate evidence only. An edit path never keeps a copy of the terminal's text.
public struct Reflow: Sendable, Equatable {
    public let columns: Int
    let origins: [RowOrigin]
}

/// Destination of column zero and the number of cells carried from one old row.
/// A negative row starts above the live board. Its suffix can still be visible.
struct RowOrigin: Sendable, Equatable {
    let row: Int
    let column: Int
    let length: Int
}

struct RecordedRows {
    let rows: [RetainedRow]
    let columns: Int
    let height: Int
    let historyLimit: Int
    let padding: Int
}

struct Cursor {
    let row: Int
    let column: Int
    let pending: Bool
}

/// Layout uses only the recorded rows. Cursor placement observes that layout
/// and never decides which words survive a change in geometry.
struct ReflowPlan {
    let cells: [[UInt8]]
    let scrollback: Scrollback
    let cursor: Cursor
    let mapping: Reflow

    init(source: RecordedRows, columns: Int, cursor: Cursor) {
        let layout = Layout(source: source, columns: columns)
        let result = layout.repack()
        let blank = Array(repeating: UInt8(32), count: columns)
        cells = result.rows.suffix(source.height).map { row in
            if row.bytes.isEmpty { return blank }
            return row.bytes + blank.dropFirst(row.bytes.count)
        }
        scrollback = Scrollback(rows: result)
        self.cursor = layout.place(cursor)
        mapping = Reflow(columns: columns, origins: layout.origins)
    }
}

private struct Line {
    let rows: Range<Int>
    let length: Int
    let first: Int
    let count: Int

    init(rows: Range<Int>, length: Int, first: Int, columns: Int) {
        self.rows = rows
        self.length = length
        self.first = first
        count = 1 + max(0, length - 1) / columns
    }
}

private struct Layout {
    let source: RecordedRows
    let columns: Int
    let lines: [Line]
    let top: Int

    init(source: RecordedRows, columns: Int) {
        self.source = source
        self.columns = columns
        var lines = [Line]()
        var first = 0
        var start = 0
        var length = 0
        for (index, row) in source.rows.enumerated() {
            length += row.bytes.count
            let end = index + 1
            if end < source.rows.count && source.rows[end].joined { continue }
            let line = Line(rows: start..<end, length: length, first: first, columns: columns)
            lines.append(line)
            first += line.count
            start = end
            length = 0
        }
        self.lines = lines
        top = max(0, first - source.padding - source.height)
    }

    // Repack only the suffix that fits the new physical row budget. A small
    // target width must not materialize one row per byte of evicted text.
    func repack() -> RecordedRows {
        var rows = [RetainedRow]()
        let earliest = top - min(top, source.historyLimit)
        for line in lines.dropLast(source.padding) where line.first + line.count > earliest {
            let input = source.rows[line.rows]
            let bytes = input.flatMap(\.bytes)
            let written = input.flatMap(\.written)
            let start = max(0, earliest - line.first)
            for index in start..<line.count {
                let lower = index * columns
                let range = lower..<min(lower + columns, line.length)
                let mask = written[range]
                let row = RetainedRow(
                    bytes: Array(bytes[range]), joined: index > 0,
                    mask: mask.contains(false) ? Array(mask) : nil)
                rows.append(row)
            }
        }
        let padding = max(0, source.height - rows.count)
        while rows.count < source.height {
            rows.append(RetainedRow(bytes: [], joined: false, mask: nil))
        }
        return RecordedRows(
            rows: rows, columns: columns, height: source.height, historyLimit: source.historyLimit,
            padding: padding)
    }

    private var liveStart: Int { source.rows.count - source.height }

    var origins: [RowOrigin] {
        var origins = [RowOrigin]()
        for line in lines where line.rows.upperBound > liveStart {
            var offset = 0
            for index in line.rows {
                let length = source.rows[index].bytes.count
                if index >= liveStart {
                    origins.append(
                        RowOrigin(
                            row: line.first - top + offset / columns,
                            column: offset % columns, length: length))
                }
                offset += length
            }
        }
        return origins
    }

    func place(_ cursor: Cursor) -> Cursor {
        let index = liveStart + cursor.row
        for line in lines where line.rows.contains(index) {
            // Even a trimmed gap occupies columns before the cursor. Every
            // incoming join crossed the full physical width of the source.
            let before = (index - line.rows.lowerBound) * source.columns
            let offset = before + cursor.column + (cursor.pending ? 1 : 0)
            let part = min(offset / columns, line.count - 1)
            let row = line.first + part - top
            let column = offset - part * columns
            let pending = row >= 0 && column == columns && offset == line.length
            return Cursor(
                row: min(max(0, row), source.height - 1), column: min(column, columns - 1),
                pending: pending)
        }
        preconditionFailure("The cursor belongs to one of the recorded rows")
    }
}
