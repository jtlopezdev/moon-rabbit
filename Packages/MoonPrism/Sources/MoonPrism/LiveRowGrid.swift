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

    // Partial edits keep the flag. A false positive costs one width lookup.
    private var mayContainWide: Bool
    var origin: Origin
    var joined: Bool { origin == .wrapped }
    var anchors = [LiveCommandAnchor]()
    private var head: LiveCellRun
    private var tail: LiveCellRun?

    init(origin: Origin = .independent, cells: [LiveCell] = []) {
        self.origin = origin
        mayContainWide = !cells.isEmpty
        head = LiveCellRun(cells)
    }

    // If the whole allocation fits, any slice of it fits too. Check the
    // exact width for larger backings and rows built from two buffers.
    func fitsWithoutReflow(_ columns: Int) -> Bool {
        if joined { return false }
        if tail == nil, head.storage.count <= columns { return true }
        return count <= columns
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

    func storedCells() -> [LiveCell] {
        if tail == nil, count == head.storage.count { return head.storage }
        var view = [LiveCell]()
        view.reserveCapacity(count)
        view.append(contentsOf: head.cells)
        if let tail { view.append(contentsOf: tail.cells) }
        return view
    }

    // The caller supplies a boundary strictly inside the row.
    func cut(at end: Int) -> Int {
        mayContainWide && self[end].width == 0 ? end - 1 : end
    }
}

extension LiveRowGrid {
    mutating func put(_ cell: LiveCell, at index: Int) {
        makeEditable()
        if cell.width == 2 { mayContainWide = true }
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

    func projected(_ length: Int) -> String {
        var bytes = [UInt8]()
        bytes.reserveCapacity(length)
        head.project(length, into: &bytes)
        if length > head.count { tail?.project(length - head.count, into: &bytes) }
        return String(decoding: bytes, as: UTF8.self)
    }
}

// A freshly printed soft wrap has independent allocations on either side.
// Keep at most two runs. Further unrelated joins extend the second run,
// so moving a cut through it need not copy the unchanged first run.
extension LiveRowGrid {
    func portion(_ range: Range<Int>) -> Self {
        var part = Self()
        part.mayContainWide = mayContainWide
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
        if part.mayContainWide { mayContainWide = true }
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
            tail?.makeEditable()
            tail?.storage.append(contentsOf: part.cells)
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

    // During a drag a small suffix often shares the preceding row's
    // allocation. Copying it now would break the next contiguous join.
    mutating func compact(after history: LivePageHistory) {
        if head.isSmallFragment && !sharesPredecessor(in: history) { head.makeEditable() }
        tail?.compactTail(after: head)
    }

    private func sharesPredecessor(in history: LivePageHistory) -> Bool {
        guard joined, history.limit > 1, let previous = history.last else { return false }
        return head.follows(previous.tail ?? previous.head)
    }

    mutating func prepareForDisplay() {
        if tail != nil || head.isSmallFragment { makeEditable() }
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
