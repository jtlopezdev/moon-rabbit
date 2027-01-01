// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

extension LiveSession {
    /// Apply a resize and carry the caller's selection through that exact
    /// transition. Supply ranges from the current document in any order.
    /// If any selected text is lost, discard the entire selection. A rejected
    /// resize changes neither the session nor the supplied ranges.
    public mutating func resize(_ destination: LiveSize, preserving ranges: inout [LiveSelection])
        -> Bool
    {
        guard !ranges.isEmpty else { return resize(destination) }
        let before = document
        guard resize(destination) else { return false }
        let after = document
        let next: [LiveSelection]
        if before.page.alternate || before.page.columns == after.page.columns {
            next = ranges.compactMap { after.movePhysical($0, from: before) }
        } else {
            var reflow = LiveSelectionReflow(from: before, to: after)
            next = reflow.move(ranges)
        }
        ranges = next.count == ranges.count ? next : []
        return true
    }
}

extension LiveDocument {
    fileprivate var used: Int { rows.upperBound - page.unused }

    fileprivate func length(_ row: Int) -> Int {
        page.physicalRow(at: row).textRow(page.columns).text.utf16.count
    }

    // A deep selection can cross the whole history. Read the wrap flag
    // directly so the walk does not copy each row and its cell buffers.
    fileprivate func continues(_ row: Int) -> Bool {
        guard row > 0, row < rows.upperBound else { return false }
        if row < page.historyCount { return page.retained[row].joined }
        return page.lines[row - page.historyCount].joined
    }

    // Height moves rows across the viewport boundary. Only eviction changes
    // their document coordinates. On the alternate page a width change can
    // hide or expose cells without rewrapping any row.
    fileprivate func movePhysical(_ range: LiveSelection, from old: Self) -> LiveSelection? {
        let shift = used - old.used
        let first = LivePosition(row: range.first.row + shift, offset: range.first.offset)
        let last = LivePosition(row: range.last.row + shift, offset: range.last.offset)
        guard old.contains(range.first), old.contains(range.last),
            let result = selection(from: first, to: last)
        else { return nil }
        if page.columns != old.page.columns {
            for row in range.first.row..<range.last.row {
                guard old.length(row) == length(row + shift) else { return nil }
            }
        }
        return result
    }
}

// Reflow preserves the sequence of stored columns, including wide tails
// but excluding wrap padding. Measure from the end so dropping a prefix
// cannot retarget an endpoint to another occurrence of the same text.
// Only the two endpoint rows need conversion to and from UTF-16.
private struct LiveSelectionReflow {
    private var source: Line
    private var target: Line

    init(from old: LiveDocument, to next: LiveDocument) {
        source = Line(document: old, row: old.used - 1)
        target = Line(document: next, row: next.used - 1)
    }

    mutating func move(_ ranges: [LiveSelection]) -> [LiveSelection] {
        // A single selection already gives us the two endpoints in order.
        if ranges.count == 1 {
            let range = ranges[0]
            guard let last = place(range.last), let first = place(range.first),
                let selection = selection(from: first, to: last)
            else { return [] }
            return [selection]
        }
        // Walk once, even for disjoint or overlapping ranges. Restore the
        // caller's order after mapping the unique insertion points.
        var moved = [LivePosition: LivePosition]()
        let points = Set(ranges.flatMap { [$0.first, $0.last] })
        for point in points.sorted(by: >) {
            guard let next = place(point) else { return [] }
            moved[point] = next
        }
        return ranges.compactMap { range in
            guard let first = moved[range.first], let last = moved[range.last] else { return nil }
            return selection(from: first, to: last)
        }
    }

    private func selection(from first: LivePosition, to last: LivePosition) -> LiveSelection? {
        let end = target.trailing(last)
        guard first < end else { return nil }
        return target.document.selection(from: first, to: end)
    }

    private mutating func place(_ point: LivePosition) -> LivePosition? {
        let old = source.document
        guard old.contains(point) else { return nil }
        if point.row >= old.used {
            return LivePosition(row: target.document.used + (point.row - old.used), offset: 0)
        }
        source.seek(point.row) { target.previousLine() }
        let line = old.page.physicalRow(at: point.row)
        let anchor = line.anchor(atUTF16Offset: point.offset)
        return target.locate(source.suffix + line.count - anchor.column, within: anchor.within)
    }

    private struct Line {
        let document: LiveDocument
        var row: Int
        var suffix = 0

        mutating func previousLine() {
            while document.continues(row) { row -= 1 }
            row -= 1
            suffix = 0
        }

        // Skip complete logical lines by their wrap flags alone.
        mutating func seek(_ destination: Int, crossing: () -> Void) {
            var end = row + 1
            while row > destination {
                if !document.continues(row) {
                    crossing()
                    suffix = 0
                    end = row
                }
                row -= 1
            }
            for index in (row + 1)..<end { suffix += document.page.physicalRow(at: index).count }
        }

        mutating func locate(_ distance: Int, within: Int) -> LivePosition? {
            while row >= 0 {
                let line = document.page.physicalRow(at: row)
                if distance <= suffix + line.count {
                    let column = suffix + line.count - distance
                    return LivePosition(row: row, offset: line.utf16Offset(at: column) + within)
                }
                guard document.continues(row) else { return nil }
                suffix += line.count
                row -= 1
            }
            return nil
        }

        // At a wrap a start belongs on the next row, an end on the previous
        // row. Neither choice should highlight a layout-only separator.
        func trailing(_ point: LivePosition) -> LivePosition {
            guard point.offset == 0, document.continues(point.row) else { return point }
            return LivePosition(row: point.row - 1, offset: document.length(point.row - 1))
        }
    }
}

extension LiveRowGrid {
    // Valid insertion points can be inside a combining sequence or between
    // the two spaces masking a wide glyph. Keep that displacement intact.
    fileprivate func anchor(atUTF16Offset offset: Int) -> (column: Int, within: Int) {
        var remaining = offset
        let column = head.columns(consuming: &remaining)
        guard column == head.count, let tail else { return (column, remaining) }
        let extra = tail.columns(consuming: &remaining)
        return (column + extra, remaining)
    }

    fileprivate func utf16Offset(at column: Int) -> Int {
        let units = head.utf16Length(column)
        guard column > head.count, let tail else { return units }
        return units + tail.utf16Length(column - head.count)
    }
}

extension LiveCellRun {
    fileprivate func columns(consuming remaining: inout Int) -> Int {
        let slice = cells
        for index in slice.indices {
            let units = slice[index].projectedUnits
            if remaining < units { return index - slice.startIndex }
            remaining -= units
        }
        return slice.count
    }

    fileprivate func utf16Length(_ columns: Int) -> Int {
        let slice = cells.prefix(columns)
        var units = 0
        for index in slice.indices { units += slice[index].projectedUnits }
        return units
    }
}

extension LiveCell {
    // Match text projection for continuations, masks and unwritten gaps.
    fileprivate var projectedUnits: Int {
        if width == 0 || style.concealed { return width }
        return text.utf8.count <= 1 ? 1 : text.utf16.count
    }
}
