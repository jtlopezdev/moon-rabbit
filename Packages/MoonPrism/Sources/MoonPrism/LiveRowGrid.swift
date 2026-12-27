// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

// A row stores only its used prefix. A wrap just before a wide glyph can leave
// a column unoccupied. The prefix omits that column, but keeps printed spaces.
struct LiveRowGrid: Sendable {
    // A removed predecessor must neither join its replacement nor turn the
    // surviving suffix into an independent beginning. A repaint without an
    // erase cannot establish that the whole suffix was replaced.
    enum Origin: Sendable {
        case independent, wrapped, detached
    }

    var origin = Origin.independent
    var joined: Bool { origin == .wrapped }
    var cells = [LiveCell]()

    // Swift String equality can fold different UTF-8 spellings. Shared
    // immutable cells give a stricter, sufficient comparison. Neither
    // address escapes the two overlapping reads.
    func sharesLayout(with other: Self) -> Bool {
        guard joined == other.joined, cells.count == other.cells.count else { return false }
        return cells.withUnsafeBufferPointer { current in
            other.cells.withUnsafeBufferPointer { current.baseAddress == $0.baseAddress }
        }
    }

    mutating func detach() {
        if joined { origin = cells.isEmpty ? .independent : .detached }
    }

    // A wide glyph clipped by the alternate page's right edge contributes
    // neither half. Preserve a visible trailing continuation for the reader.
    private func visiblePrefix(_ columns: Int) -> ArraySlice<LiveCell> {
        let clipped = cells.count > columns && cells[columns].width == 0
        return cells.prefix(clipped ? columns - 1 : columns)
    }

    func visible(_ columns: Int) -> [LiveCell] {
        if cells.count == columns { return cells }
        var view = Array(visiblePrefix(columns))
        view += repeatElement(LiveCell(), count: columns - view.count)
        return view
    }

    func reading(_ columns: Int) -> ReadingRow {
        let sample = visiblePrefix(columns).map { cell -> ReadingCell in
            if cell.text.isEmpty { return .blank }
            if cell.style.concealed { return .concealed(wide: cell.width == 2) }
            return .text(cell.text, wide: cell.width == 2)
        }
        return ReadingRow(cells: sample, continuesPrevious: joined)
    }

    mutating func put(_ cell: LiveCell, at index: Int) {
        let end = index + cell.width
        breakWide(at: index)
        breakWide(at: end)
        if end > cells.count { cells += repeatElement(LiveCell(), count: end - cells.count) }
        cells[index] = cell
        if cell.width == 2 { cells[index + 1] = LiveCell(width: 0, style: cell.style) }
        if end < cells.count { trim() }
    }

    mutating func erase(_ range: Range<Int>) {
        guard !range.isEmpty, range.lowerBound < cells.count else { return }
        breakWide(at: range.lowerBound)
        breakWide(at: range.upperBound)
        for index in range.lowerBound..<min(cells.count, range.upperBound) {
            cells[index] = LiveCell()
        }
        trim()
    }

    // Insertion moves both halves together unless the glyph straddles
    // the edit or the right edge. Deletion treats either half as a hit.
    mutating func shift(_ count: Int, at column: Int, columns: Int) {
        guard column < cells.count else { return }
        // Editing a line at a smaller width discards its hidden suffix.
        // In particular a deletion cannot pull hidden letters into view.
        clip(to: columns)
        breakWide(at: column)
        if count > 0 {
            cells.insert(contentsOf: repeatElement(LiveCell(), count: count), at: column)
        } else {
            let end = min(cells.count, column - count)
            breakWide(at: end)
            cells.removeSubrange(column..<end)
        }
        clip(to: columns)
        trim()
    }

    private mutating func clip(to columns: Int) {
        guard cells.count > columns else { return }
        breakWide(at: columns)
        cells.removeSubrange(columns...)
    }

    private mutating func trim() {
        while let last = cells.last, last.width == 1 && last.text.isEmpty { cells.removeLast() }
    }

    private mutating func breakWide(at index: Int) {
        guard index < cells.count, cells[index].width == 0 else { return }
        cells[index - 1] = LiveCell()
        cells[index] = LiveCell()
    }

    func append(to output: inout String) {
        output += projected(cells[...])
    }

    func textRow(_ columns: Int) -> LiveTextRow {
        var visible = visiblePrefix(columns)
        if cells.count > columns {
            // Offscreen ink can leave unwritten cells at the visible edge.
            // Keep printed spaces, masks and visible wide continuations.
            while let cell = visible.last, cell.width == 1 && cell.text.isEmpty {
                visible.removeLast()
            }
        }
        let text = projected(visible)
        return (text, columns - visible.count, joined, visible.first?.width == 2)
    }

    // Build one row at a time. A short log entry is usually one byte per
    // cell. Keep each longer glyph's exact spelling and mask by cell width.
    private func projected(_ prefix: ArraySlice<LiveCell>) -> String {
        var bytes = [UInt8]()
        bytes.reserveCapacity(prefix.count)
        for cell in prefix where cell.width != 0 {
            if cell.style.concealed {
                bytes.append(0x20)
                if cell.width == 2 { bytes.append(0x20) }
            } else if cell.text.utf8.count <= 1 {
                bytes.append(cell.text.utf8.first ?? 0x20)
            } else {
                bytes.append(contentsOf: cell.text.utf8)
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}

// Bounded physical history. Advancing and returning rows are both O(1) per
// row on the live path. A saved branch retains value semantics.
struct LivePageHistory: Sendable, RandomAccessCollection {
    let limit: Int
    private var firstSlot = 0
    private var storage = [LiveRowGrid]()
    private(set) var endIndex = 0
    var startIndex: Int { 0 }

    init(limit: Int) { self.limit = limit }

    subscript(position: Int) -> LiveRowGrid { storage[slot(position)] }

    private func slot(_ index: Int) -> Int {
        let position = firstSlot + index
        return position < limit ? position : position - limit
    }

    mutating func append(_ row: LiveRowGrid) {
        guard limit > 0 else { return }
        let index = slot(endIndex)
        if index == storage.count {
            storage.append(row)
        } else {
            storage[index] = row
        }
        if count == limit {
            firstSlot = slot(1)
        } else {
            endIndex += 1
        }
    }

    mutating func takeNewest(_ amount: Int) -> [LiveRowGrid] {
        let newest = Array(suffix(amount))
        for position in (endIndex - amount)..<endIndex {
            storage[slot(position)] = LiveRowGrid()
        }
        endIndex -= amount
        return newest
    }
}
