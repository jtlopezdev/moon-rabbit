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

// Reflow retains a suffix of the used logical lines. Walk both grids from
// the bottom, matching hard returns. Within each line, count the UTF-16
// units after the insertion point. This identifies a specific occurrence
// even when the beginning of that line was evicted and every glyph repeats.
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
        let distance = source.suffix + old.length(point.row) - point.offset
        return target.locate(distance)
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

        // Skip complete logical lines by their wrap flags alone. Only
        // project text on the line that contains this insertion point.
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
            for index in (row + 1)..<end { suffix += document.length(index) }
        }

        mutating func locate(_ distance: Int) -> LivePosition? {
            while row >= 0 {
                let length = document.length(row)
                if distance <= suffix + length {
                    return LivePosition(row: row, offset: suffix + length - distance)
                }
                guard document.continues(row) else { return nil }
                suffix += length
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
