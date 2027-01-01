// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

extension LivePage {
    mutating func print(_ scalar: Unicode.Scalar, style: LiveStyle, wrap: Bool, insert: Bool) {
        if !scalar.isASCII, combine(scalar, concealed: style.concealed, wrap: wrap, insert: insert)
        {
            return
        }
        let text = String(scalar)
        let width = scalar.isASCII ? 1 : min(columns, LiveGlyph.width(text))
        guard width > 0 else { return }
        put(LiveCell(text: text, width: width, style: style), wrap: wrap, insert: insert)
    }

    // Keep a cluster together even if the next scalar arrives in a later feed.
    // A presentation selector can change its width after its first write.
    private mutating func combine(
        _ scalar: Unicode.Scalar, concealed: Bool, wrap: Bool, insert: Bool
    ) -> Bool {
        guard let last = lastPrint else { return false }
        var cell = lines[last.row][last.column]
        guard LiveGlyph.joins(scalar, to: cell.text) else { return false }
        cell.text.unicodeScalars.append(scalar)
        // The display and reader can only mask a complete grapheme.
        cell.style.concealed = cell.style.concealed || concealed
        let width = min(columns, LiveGlyph.width(cell.text))
        if width == cell.width {
            lines[last.row].put(cell, at: last.column, columns: columns)
        } else {
            move(row: last.row, column: last.column)
            if insert {
                editCells(-cell.width, background: cell.style.background)
            } else {
                eraseCells(cell.width, background: cell.style.background)
            }
            cell.width = width
            put(cell, wrap: wrap, insert: insert)
        }
        return true
    }

    // Each printable ASCII byte occupies one column. Only the last glyph of
    // a row segment can combine with later input or leave a wrap pending.
    mutating func printASCII(_ bytes: ArraySlice<UInt8>, style: LiveStyle) {
        var remaining = bytes
        while !remaining.isEmpty {
            wrapIfNeeded(width: 1, background: style.background)
            let segment = remaining.prefix(columns - column)
            lines[row].putASCII(segment, at: column, style: style, columns: columns)
            let next = column + segment.count
            didPrint(lastColumn: next - 1, next: next, wrap: true)
            remaining.removeFirst(segment.count)
        }
    }

    private mutating func wrapIfNeeded(width: Int, background: LiveColor?) {
        if pending || column + width > columns {
            advance(joined: true, background: background)
            column = 0
        }
    }

    private mutating func put(_ cell: LiveCell, wrap: Bool, insert: Bool) {
        if wrap { wrapIfNeeded(width: cell.width, background: cell.style.background) }
        column = min(column, columns - cell.width)
        if insert { editCells(cell.width, background: cell.style.background) }
        lines[row].put(cell, at: column, columns: columns)
        didPrint(lastColumn: column, next: column + cell.width, wrap: wrap)
    }

    private mutating func didPrint(lastColumn: Int, next: Int, wrap: Bool) {
        lastPrint = Cursor(row: row, column: lastColumn, pending: false)
        occupy(row)
        column = min(columns - 1, next)
        pending = wrap && next == columns
    }
}

extension LivePage {
    mutating func save() { saved = cursor }

    mutating func restore() {
        move(row: saved.row, column: saved.column)
        pending = saved.pending
    }

    mutating func editCells(_ count: Int, background: LiveColor? = nil) {
        let remaining = columns - column
        let delta = min(remaining, max(-remaining, count))
        lines[row].shiftAnchors(by: delta, from: column, columns: columns)
        lines[row].shift(delta, at: column, columns: columns, background: background)
        breakAfter(row)
    }

    mutating func eraseCells(_ count: Int, background: LiveColor? = nil) {
        let end = column + min(columns - column, max(0, count))
        lines[row].erase(column..<end, columns: columns, background: background)
        if end == columns { breakAfter(row) }
        interrupt()
    }

    mutating func eraseLine(_ mode: Int, background: LiveColor? = nil) {
        switch mode {
        case 0: lines[row].erase(column..<Int.max, columns: columns, background: background)
        case 1: lines[row].erase(0..<(column + 1), columns: columns, background: background)
        case 2: lines[row] = LiveRowGrid.blank(columns: columns, background: background)
        default: return
        }
        if lines[row].isEmpty { lines[row].origin = .independent }
        breakAfter(row)
    }

    private mutating func breakAfter(_ index: Int) {
        occupy(index)
        interrupt()
        if index + 1 < rows { lines[index + 1].detach() }
    }

    mutating func eraseDisplay(_ mode: Int, background: LiveColor? = nil) {
        switch mode {
        case 0, 1:
            eraseLine(mode, background: background)
            let range = mode == 0 ? (row + 1)..<rows : 0..<row
            lines.replaceSubrange(
                range,
                with: repeatElement(
                    LiveRowGrid.blank(columns: columns, background: background), count: range.count)
            )
            if mode == 0 { unused = rows - row - 1 } else { lines[row].detach() }
        case 2:
            lines = Array(
                repeating: LiveRowGrid.blank(columns: columns, background: background), count: rows)
            unused = rows - 1
            interrupt()
        default:
            guard mode == 3 else { return }
            followOutput()
            prompt.dropFirst(historyCount)
            retained = LivePageHistory(limit: retained.limit)
            lines[0].detach()
        }
    }
}

extension LivePage {
    // Positive offsets scroll upward. The caller limits the displacement
    // to the region and handles the joins at its outer edges.
    mutating func shiftRegion(from start: Int, by offset: Int, fillingWith blank: LiveRowGrid) {
        let amount = abs(offset)
        let blanks = repeatElement(blank, count: amount)
        let end = bottom + 1
        if offset > 0 {
            lines.removeSubrange(start..<(start + amount))
            lines.insert(contentsOf: blanks, at: end - amount)
        } else {
            lines.removeSubrange((end - amount)..<end)
            if amount < end - start { lines[start].detach() }
            lines.insert(contentsOf: blanks, at: start)
        }
    }
}
