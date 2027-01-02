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
    // Cache just the visible history prefix. Retained rows always fit
    // the page after reflow. Only live rows can need clipping.
    private(set) var historyView = [[LiveCell]]()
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
    var visibleRows: Range<Int> { firstVisible..<(firstVisible + rows) }
    var scrolledBack: Int { historyCount - firstVisible }

    // Selections and Find read the original rows. A long-lived document
    // must not keep an extra screen of display arrays alive.
    var document: LiveDocument {
        var snapshot = self
        snapshot.historyView = []
        return LiveDocument(page: snapshot)
    }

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
        let range = row..<min(historyCount, row + rows)
        if !range.overlaps(old..<(old + historyView.count)) {
            historyView.removeAll(keepingCapacity: true)
            historyView.reserveCapacity(range.count)
            return extendHistoryView()
        }
        if abs(movement) == 1, range.count == rows, historyView.count == rows {
            return stepHistoryView(to: range, from: old)
        }
        historyView = range.map { index in
            if historyView.indices.contains(index - old) { return historyView[index - old] }
            return retained[index].storedCells()
        }
    }

    // When both views are entirely in history, slide the cached rows
    // by one slot. Remove first so we never grow beyond the viewport.
    private mutating func stepHistoryView(to range: Range<Int>, from old: Int) {
        if range.lowerBound > old {
            historyView.removeFirst()
            historyView.append(retained[range.upperBound - 1].storedCells())
        } else {
            historyView.removeLast()
            historyView.insert(retained[range.lowerBound].storedCells(), at: 0)
        }
    }

    mutating func resizeHistoryView(from previous: Self?) {
        guard let reader else { return }
        let count = min(rows, scrolledBack)
        guard let previous else {
            historyView = Array(historyView.prefix(count))
            return extendHistoryView()
        }
        // Reflow can shift the reader and change any cut. Reuse only
        // complete, unchanged history rows at the same viewport offset.
        historyView = (0..<count).map { offset in
            let next = retained[reader.row + offset]
            if previous.historyView.indices.contains(offset),
                next.sharesLayout(with: previous.retained[previous.firstVisible + offset])
            {
                return previous.historyView[offset]
            }
            return next.storedCells()
        }
    }

    private mutating func extendHistoryView() {
        guard let reader else { return }
        for index in (reader.row + historyView.count)..<min(historyCount, reader.row + rows) {
            historyView.append(retained[index].storedCells())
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

    mutating func interrupt() {
        pending = false
        lastPrint = nil
    }

    mutating func occupy(_ index: Int) { unused = min(unused, rows - index - 1) }

    mutating func lineFeed(background: LiveColor? = nil) {
        advance(joined: false, background: background)
    }

    mutating func advance(joined: Bool, background: LiveColor?) {
        interrupt()
        if row == bottom {
            scroll(1, background: background)
        } else if row + 1 < rows {
            row += 1
        } else {
            return
        }
        if joined { lines[row].origin = .wrapped } else { lines[row].detach() }
        occupy(row)
    }

    mutating func reverseIndex(background: LiveColor? = nil) {
        interrupt()
        if row == top {
            scroll(-1, background: background)
        } else {
            row = max(0, row - 1)
        }
    }

    mutating func scroll(_ lines: Int, background: LiveColor? = nil) {
        let keep = top == 0 && bottom == rows - 1
        if keep && lines > 0 {
            let amount = min(lines, rows)
            scrollCount &+= UInt64(amount)
            retainTopRows(amount)
        } else if keep {
            movePrompt(from: top, by: -max(-rows, lines))
        }
        shift(from: top, by: lines, keep: keep, background: background)
    }

    mutating func retainTopRows(_ amount: Int) {
        let total = historyCount + amount
        // Only the newest rows of a large scroll can survive eviction.
        for index in max(0, amount - retained.limit)..<amount {
            var line = lines[index]
            line.prepareForHistory()
            retained.append(line)
        }
        prompt.dropFirst(total - historyCount)
        if let reader {
            let dropped = total - historyCount
            placeReader(reader, dropping: dropped)
            let lost = max(0, dropped - reader.row)
            if lost > 0 { historyView.removeFirst(min(historyView.count, lost)) }
            extendHistoryView()
        }
    }

    mutating func editLines(_ count: Int, background: LiveColor? = nil) {
        guard (top...bottom).contains(row) else { return }
        let offset = min(rows, max(-rows, count))
        movePrompt(from: row, by: offset)
        shift(from: row, by: -offset, keep: false, background: background)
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

    private mutating func shift(from start: Int, by count: Int, keep: Bool, background: LiveColor?)
    {
        interrupt()
        let size = bottom - start + 1
        let offset = min(size, max(-size, count))
        guard offset != 0 else { return }
        let blank = LiveRowGrid.blank(columns: columns, background: background)
        // A one-line scroll across the whole page needs no interior splice.
        if keep && offset == 1 {
            lines.removeFirst()
            lines.append(blank)
        } else {
            shiftRegion(from: start, by: offset, fillingWith: blank)
        }
        if !keep { lines[start].detach() }
        if bottom + 1 < rows { lines[bottom + 1].detach() }
        occupy(bottom)
    }
}
