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
    private var head: LiveCellRun
    private var tail: LiveCellRun?

    init(origin: Origin = .independent, cells: [LiveCell] = []) {
        self.origin = origin
        head = LiveCellRun(cells)
    }

    var startIndex: Int { 0 }
    var endIndex: Int { head.count + (tail?.count ?? 0) }

    subscript(column: Int) -> LiveCell {
        if let tail, column >= head.count { return tail[column - head.count] }
        return head[column]
    }

    func sharesLayout(with other: Self) -> Bool {
        guard joined == other.joined, head.sharesLayout(with: other.head) else { return false }
        if let tail, let next = other.tail { return tail.sharesLayout(with: next) }
        return tail == nil && other.tail == nil
    }

    mutating func detach() {
        if joined { origin = isEmpty ? .independent : .detached }
    }

    // A wide glyph clipped by the alternate page's right edge contributes
    // neither half. Preserve a visible trailing continuation for the reader.
    private func visiblePrefix(_ columns: Int) -> Slice<Self> {
        let clipped = self.count > columns && self[columns].width == 0
        return prefix(clipped ? columns - 1 : columns)
    }

    func visible(_ columns: Int, padded: Bool = true) -> [LiveCell] {
        if tail == nil, count == head.storage.count,
            count == columns || (!padded && count < columns)
        {
            return head.storage
        }
        var view = Array(visiblePrefix(columns))
        if padded { view += repeatElement(LiveCell(), count: columns - view.count) }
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
        if end > head.storage.count {
            head.storage += repeatElement(LiveCell(), count: end - head.storage.count)
        }
        head.storage[index] = cell
        if cell.width == 2 { head.storage[index + 1] = LiveCell(width: 0, style: cell.style) }
        if end < head.storage.count { trim() }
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
        if head.storage.isEmpty { head.storage.reserveCapacity(end) }
        if index > head.storage.count {
            head.storage += repeatElement(LiveCell(), count: index - head.storage.count)
        }
        var column = index
        for byte in bytes {
            let cell = LiveCell(text: String(Unicode.Scalar(byte)), style: style)
            if column == head.storage.count {
                head.storage.append(cell)
            } else {
                head.storage[column] = cell
            }
            column += 1
        }
        if end < head.storage.count { trim() }
    }

    mutating func erase(_ range: Range<Int>) {
        eraseAnchors(range)
        guard !range.isEmpty, range.lowerBound < self.count else { return }
        makeEditable()
        breakWide(at: range.lowerBound)
        breakWide(at: range.upperBound)
        for index in range.lowerBound..<Swift.min(head.storage.count, range.upperBound) {
            head.storage[index] = LiveCell()
        }
        trim()
    }

    // Insertion moves both halves together unless the glyph straddles
    // the edit or the right edge. Deletion treats either half as a hit.
    mutating func shift(_ count: Int, at column: Int, columns: Int) {
        guard column < self.count else { return }
        makeEditable()
        // Editing a line at a smaller width discards its hidden suffix.
        // In particular a deletion cannot pull hidden letters into view.
        clip(to: columns)
        breakWide(at: column)
        if count > 0 {
            head.storage.insert(contentsOf: repeatElement(LiveCell(), count: count), at: column)
        } else {
            let end = Swift.min(head.storage.count, column - count)
            breakWide(at: end)
            head.storage.removeSubrange(column..<end)
        }
        clip(to: columns)
        trim()
    }

    private mutating func clip(to columns: Int) {
        guard head.storage.count > columns else { return }
        breakWide(at: columns)
        head.storage.removeSubrange(columns...)
    }

    private mutating func trim() {
        while let last = head.storage.last, last.width == 1 && last.text.isEmpty {
            head.storage.removeLast()
        }
    }

    private mutating func breakWide(at index: Int) {
        guard index < head.storage.count, head.storage[index].width == 0 else { return }
        head.storage[index - 1] = LiveCell()
        head.storage[index] = LiveCell()
    }

    func append(to output: inout String) {
        output += projected(count)
    }

    func textRow(_ columns: Int) -> LiveTextRow {
        var visible = visiblePrefix(columns)
        if self.count > columns {
            // Offscreen ink can leave unwritten cells at the visible edge.
            // Keep printed spaces, masks and visible wide continuations.
            while let cell = visible.last, cell.width == 1 && cell.text.isEmpty {
                visible.removeLast()
            }
        }
        let text = projected(visible.count)
        return (text, columns - visible.count, joined, visible.first?.width == 2)
    }

    private func projected(_ length: Int) -> String {
        var bytes = [UInt8]()
        bytes.reserveCapacity(length)
        head.project(length, into: &bytes)
        if length > head.count { tail?.project(length - head.count, into: &bytes) }
        return String(decoding: bytes, as: UTF8.self)
    }
}

// A freshly printed soft wrap has independent allocations on either side.
// Share up to two runs, never a chain of rows. Further unrelated joins
// append to a flat row, as do ordinary edits.
extension LiveRowGrid {
    func portion(_ range: Range<Int>) -> Self {
        var part = Self()
        let cut = head.count
        if let tail, range.lowerBound >= cut {
            part.head = tail.portion((range.lowerBound - cut)..<(range.upperBound - cut))
        } else {
            part.head = head.portion(range.lowerBound..<Swift.min(cut, range.upperBound))
            if range.upperBound > cut { part.tail = tail?.portion(0..<(range.upperBound - cut)) }
        }
        return part
    }

    mutating func append(_ part: Self) {
        guard !part.isEmpty else { return }
        if isEmpty {
            head = part.head
            tail = part.tail
            return
        }
        append(part.head)
        if let next = part.tail { append(next) }
    }

    private mutating func append(_ part: LiveCellRun) {
        if tail == nil {
            if !head.extend(part) { tail = part }
        } else if tail?.extend(part) != true {
            makeEditable()
            head.storage.append(contentsOf: part.cells)
        }
    }

    mutating func splitWideHead() -> Self? {
        guard last?.width == 2 else { return nil }
        let glyph = portion((count - 1)..<count)
        let prefix = portion(0..<(count - 1))
        head = prefix.head
        tail = prefix.tail
        return glyph
    }

    mutating func compact() {
        head.compact()
        tail?.compact()
    }

    mutating func prepareForDisplay() {
        if tail != nil { makeEditable() }
    }

    private mutating func makeEditable() {
        head.makeEditable()
        if let tail {
            head.storage.append(contentsOf: tail.cells)
            self.tail = nil
        }
    }
}

typealias LivePageHistory = RetainedRows<LiveRowGrid>
