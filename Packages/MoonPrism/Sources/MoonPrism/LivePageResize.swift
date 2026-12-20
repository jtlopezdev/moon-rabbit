// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

extension LivePage {
    mutating func resize(columns: Int, rows: Int) {
        guard columns != self.columns || rows != self.rows else { return }
        if alternate || columns == self.columns {
            resizePhysical(columns: columns, rows: rows)
        } else {
            reflow(columns: columns, rows: rows)
        }
        self.columns = columns
        top = 0
        bottom = rows - 1
    }

    private mutating func resizePhysical(columns: Int, rows: Int) {
        let change = HeightChange(from: self.rows, to: rows, unused: unused, history: historyCount)
        lastPrint = lastPrint.flatMap { location in
            let width = lines[location.row].cells[location.column].width
            guard change.kept.contains(location.row), location.column + width <= columns else {
                return nil
            }
            return change.place(location)
        }
        var next = retained.takeNewest(change.restored)
        for line in lines.prefix(change.kept.lowerBound) { retained.append(line) }
        next += lines[change.kept]
        next += repeatElement(LiveRowGrid(), count: change.fill)
        unused = unused - (self.rows - change.kept.upperBound) + change.fill
        lines = next
        func project(_ point: Cursor) -> Cursor {
            let moved = change.place(point)
            return Cursor(
                row: moved.row, column: min(moved.column, columns - 1),
                pending: moved.pending && self.columns == columns)
        }
        place(project(cursor))
        saved = project(saved)
    }

    private mutating func place(_ point: Cursor) {
        row = point.row
        column = point.column
        pending = point.pending
    }

    private mutating func reflow(columns: Int, rows: Int) {
        var layout = LivePageLayout(columns: columns, rows: rows, history: retained)
        var current = cursor
        var previous = saved
        var printed: Cursor?
        for (index, line) in lines.dropLast(unused).enumerated() {
            layout.append(line)
            if index == row { current = layout.project(cursor, in: line) }
            if index == saved.row { previous = layout.project(saved, in: line) }
            if let lastPrint, index == lastPrint.row {
                printed = layout.project(lastPrint, in: line)
            }
        }
        let used = self.rows - unused
        place(layout.place(current, used: used, rows: rows, source: cursor))
        saved = layout.place(previous, used: used, rows: rows, source: saved)
        lastPrint = printed.flatMap { layout.survivingGlyph($0, rows: rows) }
        unused = max(0, rows - layout.total)
        layout.finish()
        lines = layout.output.takeNewest(rows - unused)
        lines += repeatElement(LiveRowGrid(), count: unused)
        retained = LivePageHistory(limit: retained.limit)
        for line in layout.output { retained.append(line) }
    }
}

// Stream rows into a bounded destination. Narrowing very wide lines
// must not allocate a row for each evicted character.
private struct LivePageLayout {
    let columns: Int
    var output: LivePageHistory
    private(set) var total = 0
    private var line = LiveRowGrid()
    private var start = (row: 0, column: 0)

    init(columns: Int, rows: Int, history: LivePageHistory) {
        self.columns = columns
        let limit = min(history.limit, Int.max - rows) + rows
        output = LivePageHistory(limit: limit)
        for line in history { append(line) }
    }

    mutating func append(_ source: LiveRowGrid) {
        // The first retained row may continue a line whose beginning was evicted.
        // Starting a new layout must not turn that suffix into an independent line.
        if total == 0 || !source.joined { begin(source.origin) }
        start = (total - 1, line.cells.count)
        for cell in source.cells where cell.width != 0 {
            if line.cells.count + cell.width > columns { begin(.wrapped) }
            line.put(cell, at: line.cells.count)
        }
    }

    private mutating func begin(_ origin: LiveRowGrid.Origin) {
        if total > 0 { finish() }
        line = LiveRowGrid(origin: origin)
        total += 1
    }

    mutating func finish() { output.append(line) }

    // Project the insertion cursor, saved cursor and preceding glyph only
    // after determining the layout of the text.
    func project(_ cursor: Cursor, in source: LiveRowGrid) -> Cursor {
        var point = start
        let target = cursor.column + (cursor.pending ? 1 : 0)
        for (index, cell) in source.cells.enumerated() where cell.width != 0 {
            if point.column + cell.width > columns { point = (point.row + 1, 0) }
            if target < index + cell.width {
                let offset = target - index
                return Cursor(row: point.row, column: point.column + offset, pending: false)
            }
            point.column += cell.width
        }
        let gap = target - source.cells.count
        let pending = gap == 0 && point.column == columns
        return Cursor(
            row: point.row, column: min(columns - 1, point.column + gap), pending: pending)
    }

    func place(_ point: Cursor, used: Int, rows: Int, source: Cursor) -> Cursor {
        let top = max(0, total - rows)
        if source.row >= used {
            let row = min(rows - 1, total - top + source.row - used)
            return Cursor(row: row, column: min(columns - 1, source.column), pending: false)
        }
        return Cursor(
            row: max(0, point.row - top), column: point.column,
            pending: point.row >= top && point.pending)
    }

    func survivingGlyph(_ point: Cursor, rows: Int) -> Cursor? {
        let top = max(0, total - rows)
        guard point.row >= top else { return nil }
        return Cursor(row: point.row - top, column: point.column, pending: false)
    }
}
