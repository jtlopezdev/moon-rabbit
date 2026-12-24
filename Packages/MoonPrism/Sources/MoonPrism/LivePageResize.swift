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
            layout.append(line.cells, origin: line.origin) { piece in
                current = piece.project(cursor, on: index) ?? current
                previous = piece.project(saved, on: index) ?? previous
                if let lastPrint {
                    printed = piece.project(lastPrint, on: index) ?? printed
                }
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
struct LivePageLayout {
    let columns: Int
    var output: LivePageHistory
    private(set) var total = 0
    private var line = LiveRowGrid()

    init(columns: Int, rows: Int, history: LivePageHistory) {
        self.columns = columns
        let limit = min(history.limit, Int.max - rows) + rows
        output = LivePageHistory(limit: limit)
        for line in history { append(line.cells, origin: line.origin) { _ in } }
    }

    mutating func append(
        _ cells: some Sequence<LiveCell>, origin: LiveRowGrid.Origin, emit: (Piece) -> Void
    ) {
        // The first retained row may continue a line whose beginning was evicted.
        // Starting a new layout must not turn that suffix into an independent line.
        if total == 0 || origin != .wrapped { begin(origin) }
        var start = 0
        var end = 0
        for cell in cells {
            // The head decides fit for the whole glyph. Its styled tail follows unchanged.
            if cell.width > 0 && line.cells.count + cell.width > columns {
                emit(piece(start..<end, final: false))
                begin(.wrapped)
                start = end
            }
            line.cells.append(cell)
            end += 1
        }
        emit(piece(start..<end, final: true))
    }

    private mutating func begin(_ origin: LiveRowGrid.Origin) {
        if total > 0 { finish() }
        line = LiveRowGrid(origin: origin)
        total += 1
    }

    mutating func finish() { output.append(line) }

    // Only stored slots contribute to the span. A gap before a wide glyph has no source.
    private func piece(_ source: Range<Int>, final: Bool) -> Piece {
        Piece(
            source: source, row: total - 1, column: line.cells.count - source.count,
            columns: columns, final: final)
    }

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
