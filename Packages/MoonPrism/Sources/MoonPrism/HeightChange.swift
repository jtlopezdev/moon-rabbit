// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// Keep physical rows intact. The cursor observes the new viewport only
/// after unused space, returning history and any evictions are determined.
struct HeightChange {
    let rows: Int
    let kept: Range<Int>
    let restored: Int
    let fill: Int

    init(from old: Int, to rows: Int, unused: Int, history: Int) {
        self.rows = rows
        let shrink = max(0, old - rows)
        let grow = max(0, rows - old)
        let trim = min(shrink, unused)
        kept = (shrink - trim)..<(old - trim)
        restored = min(grow, history)
        fill = grow - restored
    }

    var offset: Int { restored - kept.lowerBound }

    func place(_ cursor: Cursor) -> Cursor {
        Cursor(
            row: min(max(0, cursor.row + offset), rows - 1), column: cursor.column,
            pending: cursor.pending && kept.contains(cursor.row))
    }
}
