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
        var next = transferRows(for: change)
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

    private mutating func transferRows(for change: HeightChange) -> [LiveRowGrid] {
        guard change.restored > 0 else {
            retainTopRows(change.kept.lowerBound)
            return []
        }
        let restored = retained.takeNewest(change.restored, replacingWith: LiveRowGrid())
        placeReader(reader, dropping: 0)
        return restored
    }

    private mutating func place(_ point: Cursor) {
        row = point.row
        column = point.column
        pending = point.pending
    }

    private mutating func reflow(columns: Int, rows: Int) {
        var layout = LivePageLayout(
            columns: columns, rows: rows, history: retained, reader: reader, prompt: prompt.row)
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
        lines = layout.output.takeNewest(rows - unused, replacingWith: LiveRowGrid())
        lines += fill.prefix(unused)
        lines += repeatElement(LiveRowGrid(), count: rows - lines.count)
        retained = layout.output.withLimit(retained.limit)
        prompt.dropFirst(layout.top - historyCount)
        placeReader(layout.reader, dropping: layout.top - historyCount)
    }
}

// Stream rows into a bounded destination. Narrowing very wide lines
// must not allocate a row for each evicted character.
struct LivePageLayout {
    let columns: Int
    let rows: Int
    var output: LivePageHistory
    private(set) var total = 0
    private(set) var reader: Cursor?
    private(set) var promptRow: Int?
    var top: Int { max(0, total - rows) }
    private var line = LiveRowGrid()

    init(
        columns: Int, rows: Int, history: LivePageHistory, reader: Cursor? = nil, prompt: Int? = nil
    ) {
        self.columns = columns
        self.rows = rows
        let limit = min(history.limit, Int.max - rows) + rows
        // Keep the last row open. A continuation on the screen can still extend it.
        if !history.isEmpty && history.allSatisfy({ !$0.joined && $0.count <= columns }) {
            output = history.withLimit(limit)
            total = history.count
            line = output.takeNewest(1, replacingWith: LiveRowGrid())[0]
            self.reader = reader.map {
                Cursor(row: $0.row, column: min($0.column, columns - 1), pending: false)
            }
            promptRow = prompt.flatMap { history.indices.contains($0) ? $0 : nil }
            return
        }
        output = LivePageHistory(limit: limit)
        var projected: Cursor?
        for (index, line) in history.enumerated() {
            append(line, startsPrompt: index == prompt) { piece in
                if let reader { projected = piece.project(reader, on: index) ?? projected }
            }
        }
        self.reader = projected
    }

    mutating func append(_ source: LiveRowGrid, startsPrompt: Bool, emit: (Piece) -> Void) {
        guard startsPrompt else { return append(source, emit: emit) }
        // A wrapped row can join the middle of its predecessor. Only keep
        // a repaint target if the original row start is still a row start.
        var aligned: Int?
        append(source) { piece in
            if piece.source.lowerBound == 0 && piece.column == 0 { aligned = piece.row }
            emit(piece)
        }
        promptRow = aligned
    }

    // Reuse a fitting row. A later continuation can still extend it.
    private mutating func append(_ source: LiveRowGrid, emit: (Piece) -> Void) {
        guard !source.joined, source.count <= columns else {
            return append(
                source.count, origin: source.origin, anchors: source.anchors,
                take: source.portion, emit: emit)
        }
        begin(source)
        emit(piece(source.indices, final: true))
    }

    mutating func append(
        _ count: Int, origin: LiveRowGrid.Origin, anchors: [LiveCommandAnchor] = [],
        take: (Range<Int>) -> LiveRowGrid, emit: (Piece) -> Void
    ) {
        // The first retained row can continue an evicted prefix.
        if total == 0 || origin != .wrapped { begin(LiveRowGrid(origin: origin)) }
        var start = 0
        var next = 0
        while next < count {
            let cut = min(count, next + columns - line.count)
            line.append(take(next..<cut))
            next = cut
            guard next < count else { break }
            // A wide head in the last slot belongs with its tail on the next row.
            let head = line.splitWideHead()
            let end = next - (head == nil ? 0 : 1)
            emitPart(start..<end, final: false, anchors: anchors, emit: emit)
            begin(LiveRowGrid(origin: .wrapped))
            if let head { line.append(head) }
            start = end
        }
        emitPart(start..<count, final: true, anchors: anchors, emit: emit)
    }

    private mutating func emitPart(
        _ range: Range<Int>, final: Bool, anchors: [LiveCommandAnchor], emit: (Piece) -> Void
    ) {
        let part = piece(range, final: final)
        for var anchor in anchors {
            let source = Cursor(row: 0, column: anchor.column, pending: false)
            guard let target = part.project(source, on: 0) else { continue }
            anchor.column = anchor.kind.column(at: target)
            line.mark(anchor)
        }
        emit(part)
    }

    private mutating func begin(_ next: LiveRowGrid) {
        if total > 0 { finish() }
        line = next
        total += 1
    }

    mutating func finish() {
        line.compact()
        output.append(line)
    }

    // Only stored slots contribute to the span. A gap before a wide glyph has no source.
    private func piece(_ source: Range<Int>, final: Bool) -> Piece {
        Piece(
            source: source, row: total - 1, column: line.count - source.count,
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
