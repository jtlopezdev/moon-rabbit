// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// An insertion point in the physical document, oldest row first. Offsets
/// count UTF-16 units of visible text within the row, excluding any break.
public struct LivePosition: Sendable, Comparable, Hashable {
    public let row: Int
    public let offset: Int

    public init(row: Int, offset: Int) {
        self.row = row
        self.offset = offset
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.row, lhs.offset) < (rhs.row, rhs.offset)
    }
}

/// Half-open endpoints in document order. Keep the original anchor separately
/// during a drag so that crossing it can reverse the selection.
public struct LiveSelection: Sendable, Equatable {
    public let first: LivePosition
    public let last: LivePosition
    public var rows: Range<Int> { first.row..<(last.row + 1) }
}

public struct LiveDocument: Sendable {
    let page: LivePage

    public var rows: Range<Int> { 0..<(page.historyCount + page.rows) }

    public var viewport: Range<Int> {
        let start = page.historyCount - page.scrolledBack
        return start..<(start + page.rows)
    }

    /// Text and layout metadata for only the currently displayed rows.
    public var viewportTextRows: [LiveTextRow] {
        page.textRows(in: viewport)
    }

    /// A full history ring can advance without changing the row numbers.
    /// Conversely, output can grow the history beneath a stationary reader.
    public func viewportMoved(from old: Self) -> Bool {
        let advances = page.scrollCount &- old.page.scrollCount
        return viewport != old.viewport || page.alternate != old.page.alternate
            || advances != page.scrolledBack - old.page.scrolledBack
    }

    public func content(in range: Range<Int>) -> (lines: [[LiveCell]], joins: [Bool])? {
        guard range.lowerBound >= 0, range.upperBound <= rows.upperBound else { return nil }
        let lines = range.map { page.physicalRow(at: $0) }
        return (lines.map { $0.visible(page.columns, padded: false) }, lines.map(\.joined))
    }

    /// Physical rows separated by one newline each. Use the accompanying
    /// joins to distinguish layout from hard breaks without styling cells.
    public func text(in range: Range<Int>) -> (text: String, joins: [Bool])? {
        guard range.lowerBound >= 0, range.upperBound <= rows.upperBound else { return nil }
        var joins = [Bool]()
        joins.reserveCapacity(range.count)
        let text = page.projectText(
            in: range, length: { $0.visibleTextColumns(page.columns) },
            beginRow: { index, joined, bytes in
                if index != range.lowerBound { bytes.append(10) }
                joins.append(joined)
            })
        return (text, joins)
    }

    private func line(_ row: Int) -> String {
        page.physicalRow(at: row).textRow(page.columns).text
    }

    public func end(of row: Int) -> LivePosition? {
        guard rows.contains(row) else { return nil }
        return LivePosition(row: row, offset: line(row).utf16.count)
    }

    public func contains(_ point: LivePosition) -> Bool {
        guard rows.contains(point.row), point.offset >= 0 else { return false }
        let units = line(point.row).utf16
        guard point.offset < units.count else { return point.offset == units.count }
        let index = units.index(units.startIndex, offsetBy: point.offset)
        return !(0xDC00...0xDFFF).contains(units[index])
    }

    public func selection(from start: LivePosition, to end: LivePosition) -> LiveSelection? {
        guard start != end, contains(start), contains(end) else { return nil }
        return LiveSelection(first: min(start, end), last: max(start, end))
    }

    /// Read only the selected rows. Wrap padding and layout separators never
    /// enter the text. Printed spaces and the original Unicode spelling do.
    public func text(for selection: LiveSelection) -> String? {
        let first = selection.first
        let last = selection.last
        guard contains(first), contains(last) else { return nil }
        var result = ""
        for row in selection.rows {
            if row > first.row && !page.physicalRow(at: row).joined { result.append("\n") }
            let text = line(row)
            if row != first.row && row != last.row {
                result += text
                continue
            }
            let units = text.utf16
            let start = row == first.row ? first.offset : 0
            let end = row == last.row ? last.offset : units.count
            result += String(decoding: units.prefix(end).dropFirst(start), as: UTF16.self)
        }
        return result
    }

    /// Carry coordinates only across surviving rows. A resize, replacement
    /// or even partial eviction must never silently select unrelated text.
    public func rebased(_ selection: LiveSelection, from old: Self) -> LiveSelection? {
        let advances = page.scrollCount &- old.page.scrollCount
        guard page.columns == old.page.columns, page.rows == old.page.rows,
            page.alternate == old.page.alternate, advances <= UInt64(rows.upperBound),
            old.contains(selection.first), old.contains(selection.last)
        else { return nil }
        let lost = old.page.historyCount + Int(advances) - page.historyCount
        guard lost >= 0, selection.first.row >= lost else { return nil }
        let shared = lost == 0 && page.retained.sharesStorage(with: old.page.retained)
        let start = shared ? max(page.historyCount, selection.first.row) : selection.first.row
        for row in selection.rows.dropFirst(start - selection.first.row) {
            let current = page.physicalRow(at: row - lost)
            guard current.sharesLayout(with: old.page.physicalRow(at: row)) else { return nil }
        }
        let first = LivePosition(row: selection.first.row - lost, offset: selection.first.offset)
        let last = LivePosition(row: selection.last.row - lost, offset: selection.last.offset)
        return LiveSelection(first: first, last: last)
    }
}
