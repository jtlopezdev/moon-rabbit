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

    var extras: LiveRowExtras?

    // Keep the small fields beside the run bounds to avoid padding per row.
    private(set) var head: LiveCellRun
    // Keep this conservative across partial edits and slices.
    private var mayContainWide: Bool
    private(set) var tail: LiveCellRun?
    var origin: Origin
    var joined: Bool { origin == .wrapped }

    init(origin: Origin = .independent, cells: [LiveCell] = []) {
        self.origin = origin
        mayContainWide = !cells.isEmpty
        head = LiveCellRun(cells)
    }

    var startIndex: Int { 0 }
    var endIndex: Int { head.count + (tail?.count ?? 0) }

    subscript(column: Int) -> LiveCell {
        if let tail, column >= head.count { return tail[column - head.count] }
        return head[column]
    }

    mutating func detach() {
        if joined { origin = isEmpty ? .independent : .detached }
    }

    // The caller supplies a boundary strictly inside the row.
    func cut(at end: Int) -> Int {
        guard mayContainWide else { return end }
        if let tail, end >= head.count {
            return tail.isContinuation(at: end - head.count) ? end - 1 : end
        }
        return head.isContinuation(at: end) ? end - 1 : end
    }
}

extension LiveRowGrid {
    mutating func put(_ cell: LiveCell, at index: Int, columns: Int) {
        makeEditable()
        if cell.width == 2 { mayContainWide = true }
        let end = index + cell.width
        if index == head.backingCount {
            return head.write(endingAt: end, columns: columns) { $0.appendGlyph(cell) }
        }
        fillGap(to: index)
        breakWide(at: index, background: cell.style.background)
        breakWide(at: end, background: cell.style.background)
        if end > head.storage.count {
            head.write(endingAt: end, columns: columns) { cells in
                cells += repeatElement(LiveCell(), count: end - cells.count)
            }
        }
        head.storage[index] = cell
        if cell.width == 2 { head.storage[index + 1] = LiveCell(width: 0, style: cell.style) }
        if end < head.storage.count { trim() }
    }

    // The whole range is replaced. Only a wide glyph crossing either edge
    // can leave a stray half outside the write.
    mutating func putASCII(
        _ bytes: ArraySlice<UInt8>, at index: Int, style: LiveStyle, columns: Int
    ) {
        makeEditable()
        let end = index + bytes.count
        if index > head.backingCount { fillGap(to: index) }
        if index < head.backingCount {
            breakWide(at: index, background: style.background)
            breakWide(at: end, background: style.background)
        }
        head.write(endingAt: end, columns: columns) { $0.write(bytes, at: index, style: style) }
        if end < head.storage.count { trim() }
    }

    private mutating func fillGap(to index: Int) {
        let start = head.backingCount
        guard start < index, !fills.isEmpty else { return }
        head.storage += repeatElement(LiveCell(), count: index - start)
        fills.paint(start..<index, in: &head.storage)
    }

    mutating func erase(_ range: Range<Int>, columns: Int, background: LiveColor?) {
        guard !range.isEmpty else { return }
        eraseAnchors(range)
        if range.lowerBound >= count {
            return paintPadding(range, columns: columns, color: background)
        }
        makeEditable()
        let start = cut(at: range.lowerBound)
        if range.upperBound == Int.max {
            head.storage.removeSubrange(start...)
            if background != nil || !fills.isEmpty {
                var next = LiveFills()
                next.add(start..<columns, color: background)
                fills = next
            }
            return trim()
        }
        paintPadding(range, columns: columns, color: background)
        var end = Swift.min(count, range.upperBound)
        if end < count, cut(at: end) != end { end += 1 }
        head.storage.eraseCells(in: start..<end, background: background)
        trim()
    }

    mutating func shift(_ count: Int, at column: Int, columns: Int, background: LiveColor?) {
        shiftPadding(count, at: column, columns: columns, color: background)
        guard column < self.count else { return }
        makeEditable()
        clip(to: columns)
        breakWide(at: column, background: background)
        if count > 0 {
            var blank = LiveCell()
            blank.style.background = background
            head.storage.insert(contentsOf: repeatElement(blank, count: count), at: column)
        } else {
            let end = Swift.min(head.storage.count, column - count)
            breakWide(at: end, background: background)
            head.storage.removeSubrange(column..<end)
        }
        clip(to: columns, background: background)
        trim()
    }

    private mutating func trim() {
        var end = head.backingCount
        while end > 0, head.storage[end - 1].width == 1, head.storage[end - 1].text.isEmpty {
            end -= 1
        }
        guard end < head.backingCount else { return }
        var next = LiveFills()
        next.add(head.storage[end...])
        next.add(fills, in: head.backingCount..<Int.max)
        head.storage.removeSubrange(end...)
        if !next.isEmpty || !fills.isEmpty { fills = next }
    }

    private mutating func clip(to columns: Int, background: LiveColor? = nil) {
        guard head.storage.count > columns else { return }
        breakWide(at: columns, background: background)
        head.storage.removeSubrange(columns...)
    }

    private mutating func breakWide(at index: Int, background: LiveColor? = nil) {
        guard index < head.storage.count, head.storage[index].width == 0 else { return }
        head.storage.eraseCells(in: (index - 1)..<(index + 1), background: background)
    }
}

// A freshly printed soft wrap has independent allocations on either side.
// Keep at most two runs. Further unrelated joins extend the second run,
// so moving a cut through it need not copy the unchanged first run.
extension LiveRowGrid {
    func portion(_ range: Range<Int>) -> Self {
        assert(range.lowerBound >= 0 && range.upperBound <= count)
        var part = Self()
        part.mayContainWide = mayContainWide
        guard let tail else {
            part.head = head.portion(range)
            return part
        }
        let cut = head.count
        if range.lowerBound >= cut {
            part.head = tail.portion((range.lowerBound - cut)..<(range.upperBound - cut))
        } else {
            part.head = head.portion(range.lowerBound..<Swift.min(cut, range.upperBound))
            if range.upperBound > cut { part.tail = tail.portion(0..<(range.upperBound - cut)) }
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

    mutating func prepareForHistory() {
        if let end = extras?.fills.last?.columns.upperBound, end <= count { fills = LiveFills() }
        head.prepareForHistory(mayContainWide: mayContainWide)
    }

    private mutating func makeEditable() {
        head.makeEditable()
        if let tail {
            head.storage.append(contentsOf: tail.cells)
            self.tail = nil
        }
    }
}
