// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

// A row stores only its used prefix. A wrap just before a wide glyph can leave
// a column unoccupied. The prefix omits that column, but keeps printed spaces.
struct LiveRowGrid: Sendable, RandomAccessCollection {
    // A removed predecessor must neither join its replacement nor turn the
    // surviving suffix into an independent beginning. A repaint without an
    // erase cannot establish that the whole suffix was replaced.
    enum Origin: Sendable {
        case independent, wrapped, detached
    }

    var origin: Origin
    var joined: Bool { origin == .wrapped }
    var anchors = [LiveCommandAnchor]()
    private var storage: [LiveCell]
    private var fragment: Range<Int>?

    init(origin: Origin = .independent, cells: [LiveCell] = []) {
        self.origin = origin
        storage = cells
    }

    private var cells: ArraySlice<LiveCell> { storage[fragment ?? storage.indices] }

    // Row columns always start at zero, including after a split.
    var startIndex: Int { 0 }
    var endIndex: Int { fragment?.count ?? storage.count }
    subscript(column: Int) -> LiveCell { cells[cells.startIndex + column] }

    // Swift String equality can fold different UTF-8 spellings. Shared
    // immutable cells give a stricter, sufficient comparison. Neither
    // address escapes the two overlapping reads.
    func sharesLayout(with other: Self) -> Bool {
        guard joined == other.joined, fragment == other.fragment, count == other.count
        else { return false }
        return sharesBuffer(with: other)
    }

    mutating func detach() {
        if joined { origin = cells.isEmpty ? .independent : .detached }
    }

    // A wide glyph clipped by the alternate page's right edge contributes
    // neither half. Preserve a visible trailing continuation for the reader.
    private func visiblePrefix(_ columns: Int) -> ArraySlice<LiveCell> {
        let clipped = cells.count > columns && self[columns].width == 0
        return cells.prefix(clipped ? columns - 1 : columns)
    }

    func visible(_ columns: Int, padded: Bool = true) -> [LiveCell] {
        if count == storage.count && (count == columns || (!padded && count < columns)) {
            return storage
        }
        if !padded { return Array(visiblePrefix(columns)) }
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
}

extension LiveRowGrid {
    mutating func put(_ cell: LiveCell, at index: Int) {
        makeEditable()
        let end = index + cell.width
        breakWide(at: index)
        breakWide(at: end)
        if end > storage.count { storage += repeatElement(LiveCell(), count: end - storage.count) }
        storage[index] = cell
        if cell.width == 2 { storage[index + 1] = LiveCell(width: 0, style: cell.style) }
        if end < storage.count { trim() }
    }

    // The whole range is replaced. Only a wide glyph crossing either edge
    // can leave a stray half outside the write.
    mutating func putASCII(_ bytes: ArraySlice<UInt8>, at index: Int, style: LiveStyle) {
        makeEditable()
        let end = index + bytes.count
        breakWide(at: index)
        breakWide(at: end)
        // Reserve once for a fresh row. Subsequent short runs should get
        // the array's amortized growth instead of reallocating at each end.
        if storage.isEmpty { storage.reserveCapacity(end) }
        if index > storage.count {
            storage += repeatElement(LiveCell(), count: index - storage.count)
        }
        var column = index
        for byte in bytes {
            let cell = LiveCell(text: String(Unicode.Scalar(byte)), style: style)
            if column == storage.count { storage.append(cell) } else { storage[column] = cell }
            column += 1
        }
        if end < storage.count { trim() }
    }

    mutating func erase(_ range: Range<Int>) {
        // Zsh marks the new prompt before it clears the display from the
        // cursor. Keep that boundary, but retire an erased completed prompt.
        if !anchors.isEmpty {
            anchors.removeAll {
                range.contains($0.column) && ($0.column != range.lowerBound || $0.completed)
            }
        }
        guard !range.isEmpty, range.lowerBound < cells.count else { return }
        makeEditable()
        breakWide(at: range.lowerBound)
        breakWide(at: range.upperBound)
        for index in range.lowerBound..<Swift.min(storage.count, range.upperBound) {
            storage[index] = LiveCell()
        }
        trim()
    }

    // Insertion moves both halves together unless the glyph straddles
    // the edit or the right edge. Deletion treats either half as a hit.
    mutating func shift(_ count: Int, at column: Int, columns: Int) {
        guard column < cells.count else { return }
        makeEditable()
        // Editing a line at a smaller width discards its hidden suffix.
        // In particular a deletion cannot pull hidden letters into view.
        clip(to: columns)
        breakWide(at: column)
        if count > 0 {
            storage.insert(contentsOf: repeatElement(LiveCell(), count: count), at: column)
        } else {
            let end = Swift.min(storage.count, column - count)
            breakWide(at: end)
            storage.removeSubrange(column..<end)
        }
        clip(to: columns)
        trim()
    }

    private mutating func clip(to columns: Int) {
        guard storage.count > columns else { return }
        breakWide(at: columns)
        storage.removeSubrange(columns...)
    }

    private mutating func trim() {
        while let last = storage.last, last.width == 1 && last.text.isEmpty { storage.removeLast() }
    }

    private mutating func breakWide(at index: Int) {
        guard index < storage.count, storage[index].width == 0 else { return }
        storage[index - 1] = LiveCell()
        storage[index] = LiveCell()
    }

    func append(to output: inout String) {
        output += projected(cells)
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

// Reflow can divide a row without copying its glyphs. A fragment indexes
// only its own columns, even when its siblings have since been evicted.
extension LiveRowGrid {
    func portion(_ range: Range<Int>) -> Self {
        var part = Self(cells: storage)
        let start = cells.startIndex + range.lowerBound
        part.fragment = start..<(start + range.count)
        return part
    }

    mutating func append(_ part: Self) {
        guard !part.isEmpty else { return }
        if isEmpty {
            storage = part.storage
            fragment = part.fragment
        } else if cells.endIndex == part.cells.startIndex && sharesBuffer(with: part) {
            fragment = cells.startIndex..<part.cells.endIndex
        } else {
            makeEditable()
            storage.append(contentsOf: part.cells)
        }
    }

    private func sharesBuffer(with other: Self) -> Bool {
        storage.withUnsafeBufferPointer { current in
            other.storage.withUnsafeBufferPointer { current.baseAddress == $0.baseAddress }
        }
    }

    mutating func splitWideHead() -> Self? {
        guard cells.last?.width == 2 else { return nil }
        let head = portion((count - 1)..<count)
        fragment = cells.startIndex..<(cells.endIndex - 1)
        return head
    }

    // Bound the stored slots a surviving fragment can pin after eviction
    // to four times its length, even on repeated narrowing.
    mutating func compact() {
        if storage.count > 4 * count { makeEditable() }
    }

    private mutating func makeEditable() {
        guard let fragment else { return }
        if fragment != storage.indices { storage = Array(storage[fragment]) }
        self.fragment = nil
    }
}

typealias LivePageHistory = RetainedRows<LiveRowGrid>
