// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

typealias LivePageHistory = RetainedRows<LiveRowGrid>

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

    init(columns: Int, rows: Int, historyLimit: Int) {
        self.columns = columns
        self.rows = rows
        output = LivePageHistory(limit: min(historyLimit, Int.max - rows) + rows)
    }

    // Check the history just once. If the screen also fits and no unused
    // space can pull history onto it, even a wrapped ring stays in place.
    init?(reflowing page: LivePage, columns: Int, rows: Int) {
        let history = page.retained
        let fits = history.allSatisfy { $0.fitsWithoutReflow(columns) }
        if fits, page.rows == rows, page.unused == 0,
            page.lines.allSatisfy({ $0.fitsWithoutReflow(columns) })
        {
            return nil
        }
        self.init(columns: columns, rows: rows, historyLimit: history.limit)
        let reader = page.reader
        let prompt = page.prompt.row
        // Keep the last row open. A continuation on the screen can still extend it.
        if fits, !history.isEmpty {
            output = history.withLimit(output.limit)
            total = history.count
            line = output.takeNewest(1, replacingWith: LiveRowGrid())[0]
            self.reader = reader?.clipped(to: columns)
            promptRow = prompt.flatMap { history.indices.contains($0) ? $0 : nil }
        } else {
            rewrap(history, reader: reader, prompt: prompt)
        }
    }

    private mutating func rewrap(_ history: LivePageHistory, reader: Cursor?, prompt: Int?) {
        var projected: Cursor?
        history.forEachRow { index, line in
            let tracked = index == reader?.row || index == prompt || line.extras != nil
            if !tracked, appendHistory(line) { return }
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

    private mutating func append(_ source: LiveRowGrid, emit: (Piece) -> Void) {
        guard !source.joined, source.count <= columns else {
            append(
                source.count, origin: source.origin, anchors: source.anchors,
                take: source.portion, emit: emit)
            if source.extras != nil || line.extras != nil {
                line.carryPadding(from: source, columns: columns)
            }
            return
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
        line.compact(after: output)
        output.append(line)
    }

    // Only stored slots contribute to the span. A gap before a wide glyph has no source.
    private func piece(_ source: Range<Int>, final: Bool) -> Piece {
        Piece(
            source: source, row: total - 1, column: line.count - source.count,
            columns: columns, final: final)
    }
}

extension LivePageLayout {
    // Most retained rows carry no position to project. Take independent
    // slices directly, or add a continuation to the open row.
    private mutating func appendHistory(_ source: LiveRowGrid) -> Bool {
        if source.joined {
            guard total > 0, line.extras == nil else { return false }
            let room = columns - line.count
            if source.count > room { return continueHistory(source, room: room) }
            line.append(source)
        } else if source.count <= columns {
            begin(source)
        } else {
            splitHistory(source)
        }
        return true
    }

    // A continuation no wider than the destination crosses at most one
    // cut. Decide the boundary before slicing so a wide glyph stays intact.
    private mutating func continueHistory(_ source: LiveRowGrid, room: Int) -> Bool {
        guard source.count <= columns else { return false }
        let cut = room == 0 ? 0 : source.cut(at: room)
        if cut > 0 { line.append(source.portion(0..<cut)) }
        var suffix = source.portion(cut..<source.count)
        suffix.origin = .wrapped
        begin(suffix)
        return true
    }

    // The open row and the first fragment are both complete. Write them
    // together. Keep the last fragment open for the next continuation.
    private mutating func splitHistory(_ source: LiveRowGrid) {
        var start = 0
        let count = source.count
        while count - start > columns {
            let cut = source.cut(at: start + columns)
            var next = source.portion(start..<cut)
            next.origin = start == 0 ? source.origin : .wrapped
            next.compact(after: output)
            if start == 0 && total > 0 {
                line.compact(after: output)
                output.append(line, next)
            } else {
                output.append(next)
            }
            total += 1
            start = cut
        }
        line = source.portion(start..<count)
        line.origin = .wrapped
        total += 1
    }
}

extension LiveRowGrid {
    // If the whole allocation fits, any slice of it fits too. Check the
    // exact width for larger backings and rows built from two buffers.
    func fitsWithoutReflow(_ columns: Int) -> Bool {
        if joined { return false }
        if tail == nil, head.backingCount <= columns { return true }
        return count <= columns
    }
}
