// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

extension LivePage {
    mutating func resize(columns: Int, rows: Int) {
        let changedWidth = columns != self.columns
        guard changedWidth || rows != self.rows else { return }
        if alternate || !changedWidth {
            resizePhysical(columns: columns, rows: rows)
            resizeHistoryView(from: nil)
        } else if var layout = LivePageLayout(reflowing: self, columns: columns, rows: rows) {
            let previous = reader == nil ? nil : self
            reflow(&layout)
            resizeHistoryView(from: previous)
        } else {
            resizeFittingRows(columns: columns)
        }
        if let row = prompt.row, row >= historyCount + rows { prompt.row = nil }
        self.columns = columns
        top = 0
        bottom = rows - 1
    }

    private mutating func resizePhysical(columns: Int, rows: Int) {
        let change = HeightChange(from: self.rows, to: rows, unused: unused, history: historyCount)
        lastPrint = lastPrint.flatMap { location in
            let width = lines[location.row][location.column].width
            guard change.kept.contains(location.row), location.column + width <= columns else {
                return nil
            }
            return change.place(location)
        }
        if rows != self.rows {
            var next = transferRows(for: change)
            next += lines[change.kept]
            next += repeatElement(LiveRowGrid(), count: change.fill)
            unused = unused - (self.rows - change.kept.upperBound) + change.fill
            lines = next
        }
        func project(_ point: Cursor) -> Cursor {
            let moved = change.place(point)
            return Cursor(
                row: moved.row, column: min(moved.column, columns - 1),
                pending: moved.pending && self.columns == columns)
        }
        place(project(cursor))
        saved = project(saved)
    }

    private mutating func transferRows(for change: HeightChange) -> [LiveRowGrid] {
        guard change.restored > 0 else {
            retainTopRows(change.kept.lowerBound)
            return []
        }
        let restored = retained.restore(change.restored)
        placeReader(reader, dropping: 0)
        return restored
    }

    private mutating func place(_ point: Cursor) {
        row = point.row
        column = point.column
        pending = point.pending
    }

    // The text, history and unpadded cells are unchanged. Project both
    // insertion points through the same right-edge rule as ordinary reflow.
    private mutating func resizeFittingRows(columns: Int) {
        func project(_ point: Cursor) -> Cursor {
            let piece = LivePageLayout.Piece(
                source: lines[point.row].indices, row: point.row, column: 0,
                columns: columns, final: true)
            return piece.project(point, on: point.row) ?? point
        }
        place(project(cursor))
        saved = project(saved)
        placeReader(reader?.clipped(to: columns), dropping: 0)
    }

    private mutating func reflow(_ layout: inout LivePageLayout) {
        var current = cursor
        var previous = saved
        var printed: Cursor?
        for (index, line) in lines.dropLast(unused).enumerated() {
            layout.append(line, startsPrompt: historyCount + index == prompt.row) { piece in
                current = piece.project(cursor, on: index) ?? current
                previous = piece.project(saved, on: index) ?? previous
                if let lastPrint {
                    printed = piece.project(lastPrint, on: index) ?? printed
                }
            }
        }
        let used = self.rows - unused
        place(layout.place(current, used: used, source: cursor))
        saved = layout.place(previous, used: used, source: saved)
        lastPrint = printed.flatMap { layout.survivingGlyph($0) }
        let firstUnused = historyCount + used
        if let row = prompt.row {
            prompt.row = row < firstUnused ? layout.promptRow : layout.total + row - firstUnused
        }
        install(layout: &layout)
    }

    private mutating func install(layout: inout LivePageLayout) {
        let rows = layout.rows
        let fill = lines.suffix(unused)
        unused = max(0, rows - layout.total)
        layout.finish()
        lines = layout.output.restore(rows - unused)
        if unused > 0 {
            lines += fill.prefix(unused)
            lines += repeatElement(LiveRowGrid(), count: rows - lines.count)
        }
        retained = layout.output.withLimit(retained.limit)
        prompt.dropFirst(layout.top - historyCount)
        placeReader(layout.reader, dropping: layout.top - historyCount)
    }
}

// The host repeatedly reads the live screen as arrays. Join its buffers
// once on entry, leaving the much larger scrollback shared.
extension RetainedRows where Row == LiveRowGrid {
    fileprivate mutating func restore(_ count: Int) -> [Row] {
        var rows = takeNewest(count, replacingWith: Row())
        for index in rows.indices { rows[index].prepareForDisplay() }
        return rows
    }
}

extension Cursor {
    func clipped(to columns: Int) -> Cursor {
        Cursor(row: row, column: min(column, columns - 1), pending: false)
    }
}
