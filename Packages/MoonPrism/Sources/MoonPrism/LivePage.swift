// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// One independently resizable terminal page. The normal page retains
/// scrollback. The alternate page preserves hidden columns without reflow.
struct LivePage: Sendable {
    var columns: Int
    var rows: Int { lines.count }
    var top = 0
    var bottom: Int
    var row = 0
    var column = 0
    var pending = false
    var saved = Cursor(row: 0, column: 0, pending: false)
    var scrollCount: UInt64 = 0
    var prompt = LivePromptGroup()
    var retained: LivePageHistory
    // A reader points into history. Keep the column when widening joins the
    // first visible glyph to an earlier row, so narrowing can find it again.
    private(set) var reader: Cursor?
    // Only the visible history prefix is immutable between scrolls. Leave
    // the live suffix and the original selection buffers independent of it.
    private var historyView = [[LiveCell]]()
    var lines: [LiveRowGrid]
    var unused: Int
    // A reflow can split the preceding glyph from the insertion cursor.
    var lastPrint: Cursor?
    let alternate: Bool

    init(columns: Int, rows: Int, historyLimit: Int, alternate: Bool) {
        self.columns = columns
        self.alternate = alternate
        bottom = rows - 1
        unused = rows - 1
        lines = Array(repeating: LiveRowGrid(), count: rows)
        retained = LivePageHistory(limit: alternate ? 0 : historyLimit)
    }

    var historyCount: Int { retained.count }
    var cursor: Cursor { Cursor(row: row, column: column, pending: pending) }
}

extension LivePage {
    private var firstVisible: Int { reader?.row ?? historyCount }
    private var visibleRows: Range<Int> { firstVisible..<(firstVisible + rows) }
    var scrolledBack: Int { historyCount - firstVisible }

    mutating func followOutput() {
        reader = nil
        historyView = []
    }

    mutating func scrollViewport(by lines: Int) {
        let movement = min(max(lines, -scrolledBack), firstVisible)
        guard movement != 0 else { return }
        let old = firstVisible
        let row = old - movement
        guard row < historyCount else { return followOutput() }
        reader = Cursor(row: row, column: 0, pending: false)
        historyView = (row..<min(historyCount, row + rows)).map { index in
            if historyView.indices.contains(index - old) { return historyView[index - old] }
            return retained[index].visible(columns, padded: false)
        }
    }

    // Reflow can change every cut. A height change preserves the overlap
    // after accounting for evictions and rows restored to the live grid.
    mutating func resizeHistoryView(reflow: Bool) {
        guard reader != nil else { return }
        historyView = reflow ? [] : Array(historyView.prefix(min(rows, scrolledBack)))
        extendHistoryView()
    }

    private mutating func extendHistoryView() {
        guard let reader else { return }
        for index in (reader.row + historyView.count)..<min(historyCount, reader.row + rows) {
            historyView.append(retained[index].visible(columns, padded: false))
        }
    }

    // The layout counts rows before eviction. A point lost above the retained
    // range lands on the oldest row. A point on the live screen follows output.
    mutating func placeReader(_ point: Cursor?, dropping count: Int) {
        guard let point else { return followOutput() }
        let row = max(0, point.row - count)
        guard row < historyCount else { return followOutput() }
        reader = Cursor(row: row, column: point.row < count ? 0 : point.column, pending: false)
    }

    func physicalRow(at index: Int) -> LiveRowGrid {
        index < historyCount ? retained[index] : lines[index - historyCount]
    }

    func cells(padded: Bool) -> [[LiveCell]] {
        if padded { return visibleRows.map { physicalRow(at: $0).visible(columns) } }
        var cells = historyView
        if cells.count == rows { return cells }
        cells.reserveCapacity(rows)
        for line in lines.prefix(rows - historyView.count) {
            cells.append(line.visible(columns, padded: false))
        }
        return cells
    }

    var viewportJoins: [Bool] {
        visibleRows.map { physicalRow(at: $0).joined }
    }

    func sharesRows(_ rows: Range<Int>, with old: Self) -> Bool {
        rows.allSatisfy { row in
            physicalRow(at: firstVisible + row).sharesLayout(
                with: old.physicalRow(at: old.firstVisible + row))
        }
    }

    var viewportClips: [LiveRowClip] {
        let below = visibleRows.upperBound
        let continues = below < historyCount + rows && physicalRow(at: below).joined
        var previousHidden = true
        return visibleRows.map { index in
            let line = physicalRow(at: index)
            let start = line.origin == .detached || (line.joined && previousHidden)
            previousHidden = line.count > columns
            let end = previousHidden || (index + 1 == below && continues)
            return (start, end)
        }
    }

    func captureViewport(byteLimit: Int) -> ReadingCapture {
        let sample = visibleRows.lazy.map { index in
            physicalRow(at: index).reading(columns)
        }
        return Reading.capture(rows: sample, byteLimit: byteLimit)
    }
}

extension LivePage {
    mutating func move(row: Int, column: Int) {
        self.row = min(max(0, row), rows - 1)
        self.column = min(max(0, column), columns - 1)
        interrupt()
    }

    mutating func margins(top: Int, bottom: Int) {
        guard top >= 0, top < bottom, bottom < rows else { return }
        self.top = top
        self.bottom = bottom
        move(row: 0, column: 0)
    }

    mutating func save() { saved = cursor }

    mutating func restore() {
        move(row: saved.row, column: saved.column)
        pending = saved.pending
    }

    mutating func interrupt() {
        pending = false
        lastPrint = nil
    }

    mutating func occupy(_ index: Int) { unused = min(unused, rows - index - 1) }

    mutating func lineFeed() { advance(joined: false) }

    mutating func advance(joined: Bool) {
        interrupt()
        if row == bottom {
            scroll(1)
        } else if row + 1 < rows {
            row += 1
        } else {
            return
        }
        if joined { lines[row].origin = .wrapped } else { lines[row].detach() }
        occupy(row)
    }

    mutating func reverseIndex() {
        interrupt()
        if row == top {
            scroll(-1)
        } else {
            row = max(0, row - 1)
        }
    }

    mutating func scroll(_ lines: Int) {
        let keep = top == 0 && bottom == rows - 1
        if keep && lines > 0 {
            let amount = min(lines, rows)
            scrollCount &+= UInt64(amount)
            retainTopRows(amount)
        } else if keep {
            movePrompt(from: top, by: -max(-rows, lines))
        }
        shift(from: top, by: lines, keep: keep)
    }

    mutating func retainTopRows(_ amount: Int) {
        let total = historyCount + amount
        for line in lines.prefix(amount).suffix(retained.limit) { retained.append(line) }
        prompt.dropFirst(total - historyCount)
        if let reader {
            let dropped = total - historyCount
            placeReader(reader, dropping: dropped)
            let lost = max(0, dropped - reader.row)
            if lost > 0 { historyView.removeFirst(min(historyView.count, lost)) }
            extendHistoryView()
        }
    }

    mutating func editLines(_ count: Int) {
        guard (top...bottom).contains(row) else { return }
        let offset = min(rows, max(-rows, count))
        movePrompt(from: row, by: offset)
        shift(from: row, by: -offset, keep: false)
        column = 0
    }

    // Reverse scrolling and explicit line edits move rows without growing
    // history. A row displaced beyond the edited region has been discarded.
    private mutating func movePrompt(from start: Int, by offset: Int) {
        guard let row = prompt.row else { return }
        let affected = (historyCount + start)...(historyCount + bottom)
        guard affected.contains(row) else { return }
        let moved = row + offset
        prompt.row = affected.contains(moved) ? moved : nil
    }

    private mutating func shift(from start: Int, by count: Int, keep: Bool) {
        interrupt()
        let size = bottom - start + 1
        let amount = abs(min(size, max(-size, count)))
        guard amount > 0 else { return }
        let blanks = repeatElement(LiveRowGrid(), count: amount)
        if count > 0 {
            lines.removeSubrange(start..<(start + amount))
            lines.insert(contentsOf: blanks, at: bottom + 1 - amount)
        } else {
            lines.removeSubrange((bottom + 1 - amount)...bottom)
            if amount < size { lines[start].detach() }
            lines.insert(contentsOf: blanks, at: start)
        }
        if !keep { lines[start].detach() }
        if bottom + 1 < rows { lines[bottom + 1].detach() }
        occupy(bottom)
    }
}
