// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

extension LivePageLayout {
    struct Piece {
        let source: Range<Int>
        let row: Int
        let column: Int
        let columns: Int
        let final: Bool

        func project(_ cursor: Cursor, on index: Int) -> Cursor? {
            guard cursor.row == index else { return nil }
            let target = cursor.column + (cursor.pending ? 1 : 0)
            // An internal cut belongs to the next piece. The last piece also owns padding.
            guard target >= source.lowerBound, final || target < source.upperBound else {
                return nil
            }
            let destination = column + target - source.lowerBound
            return Cursor(
                row: row, column: min(columns - 1, destination),
                pending: target == source.upperBound && destination == columns)
        }
    }

    func place(_ point: Cursor, used: Int, source: Cursor) -> Cursor {
        if source.row >= used {
            let row = min(rows - 1, total - top + source.row - used)
            return Cursor(row: row, column: min(columns - 1, source.column), pending: false)
        }
        return Cursor(
            row: max(0, point.row - top), column: point.column,
            pending: point.row >= top && point.pending)
    }

    func survivingGlyph(_ point: Cursor) -> Cursor? {
        guard point.row >= top else { return nil }
        return Cursor(row: point.row - top, column: point.column, pending: false)
    }
}
