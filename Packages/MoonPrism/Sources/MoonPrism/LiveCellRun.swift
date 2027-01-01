// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// A contiguous part of one row allocation. Indices in a wrapped row are
/// local to the row, even if this run starts halfway through its backing.
struct LiveCellRun: Sendable {
    // A fresh wrap can involve thousands of separate cell arrays. Keep the
    // count and reference ownership together so reflow can move these runs
    // without visiting each large array's header.
    private final class RetainedBuffer: Sendable {
        let storage: [LiveCell]
        let count: UInt32
        let continuations: UInt32

        init(_ storage: [LiveCell], mayContainWide: Bool) {
            self.storage = storage
            count = UInt32(storage.count)
            // Masked shifts fold positions modulo 32. A clear bit rules
            // out a continuation. A set bit still needs an exact check.
            var mask: UInt32 = 0
            if mayContainWide {
                for index in storage.indices where storage[index].width == 0 {
                    mask |= 1 &<< index
                }
            }
            continuations = mask
        }
    }

    private enum Buffer: Sendable {
        case live([LiveCell])
        case retained(RetainedBuffer)
    }

    private var buffer: Buffer
    // Keep this hint in the padding before the fragment bounds.
    private var smallGrowths: UInt8 = 0
    var storage: [LiveCell] {
        _read {
            switch buffer {
            case .live(let cells): yield cells
            case .retained(let row): yield row.storage
            }
        }
        _modify {
            var cells = takeStorage()
            defer { buffer = .live(cells) }
            yield &cells
        }
    }

    // Release our reference so an unshared array can be edited in place.
    // Other snapshots keep their copy. The caller restores the result.
    private mutating func takeStorage() -> [LiveCell] {
        let cells = storage
        buffer = .live([])
        return cells
    }

    mutating func write(endingAt end: Int, columns: Int, _ edit: (inout [LiveCell]) -> Void) {
        var cells = takeStorage()
        let capacity = cells.capacity
        if cells.isEmpty {
            // A short replacement should not carry an erased line's large
            // allocation into history, even when no snapshot shares it.
            smallGrowths = 0
            if capacity > 2 * end { cells = [] }
            cells.reserveCapacity(end)
        } else if end > capacity {
            // Leave little slack for a short suffix. If the row keeps growing,
            // return to doubling to amortize streams of small writes.
            let growth = smallGrowths < 2 && capacity >= 8 ? capacity / 8 : capacity
            smallGrowths = end >= 2 * capacity ? 0 : min(2, smallGrowths + 1)
            cells.reserveCapacity(max(end, min(capacity + growth, columns)))
        }
        edit(&cells)
        buffer = .live(cells)
    }

    var backingCount: Int {
        switch buffer {
        case .live(let cells): cells.count
        case .retained(let row): Int(row.count)
        }
    }

    // The extra allocation pays off on large rows. Avoid it for short
    // output, where even one object per row can dominate the text.
    mutating func prepareForHistory(mayContainWide: Bool) {
        guard case .live(let cells) = buffer,
            cells.count * MemoryLayout<LiveCell>.stride >= 1_024
        else { return }
        // A slice can rejoin another slice later. Cover the whole backing.
        buffer = .retained(RetainedBuffer(cells, mayContainWide: mayContainWide || bounds != nil))
    }

    // The live grid is bounded by LiveSize.maximumColumns. Keep the
    // bounds small because every retained row carries room for two runs.
    private var bounds: Range<UInt16>?
    // Nil denotes a whole row. Rejoining every fragment still records
    // the wrap boundary change for callers comparing layouts.
    private var fragment: Range<Int>? {
        bounds.map { Int($0.lowerBound)..<Int($0.upperBound) }
    }

    init(_ storage: [LiveCell]) { buffer = .live(storage) }

    var count: Int {
        guard let bounds else { return backingCount }
        return Int(bounds.upperBound) - Int(bounds.lowerBound)
    }
    var coversStorage: Bool { bounds == nil || count == backingCount }
    var cells: ArraySlice<LiveCell> { storage[fragment ?? storage.indices] }

    subscript(column: Int) -> LiveCell { storage[(fragment?.lowerBound ?? 0) + column] }

    func isContinuation(at column: Int) -> Bool {
        let index = (fragment?.lowerBound ?? 0) + column
        if case .retained(let row) = buffer, row.continuations & (1 &<< index) == 0 {
            return false
        }
        return storage[index].width == 0
    }

    func portion(_ range: Range<Int>) -> Self {
        var part = self
        let base = Int(bounds?.lowerBound ?? 0)
        part.bounds = UInt16(base + range.lowerBound)..<UInt16(base + range.upperBound)
        return part
    }

    // A buffer identity is stronger than Swift String equality, which can
    // fold different UTF-8 spellings. Neither address escapes the two reads.
    private func sharesBuffer(with other: Self) -> Bool {
        if case .retained(let a) = buffer, case .retained(let b) = other.buffer, a === b {
            return true
        }
        return storage.withUnsafeBufferPointer { current in
            other.storage.withUnsafeBufferPointer { current.baseAddress == $0.baseAddress }
        }
    }

    func sharesLayout(with other: Self) -> Bool {
        bounds == other.bounds && count == other.count && sharesBuffer(with: other)
    }

    // A small surviving fragment must not pin a much larger evicted row.
    var isSmallFragment: Bool { bounds != nil && backingCount > 4 * count }

    // Only slices can be adjacent. A whole nonempty allocation has
    // no space before or after its initialized cells.
    private func combinedBounds(with part: Self) -> Range<UInt16>? {
        guard let bounds, let next = part.bounds, bounds.upperBound == next.lowerBound,
            sharesBuffer(with: part)
        else { return nil }
        return bounds.lowerBound..<next.upperBound
    }

    func follows(_ previous: Self) -> Bool { previous.combinedBounds(with: self) != nil }

    mutating func extend(_ part: Self) -> Bool {
        guard let joined = combinedBounds(with: part) else { return false }
        bounds = joined
        return true
    }

    // A complete first run can keep a smaller allocation across drag
    // steps and still use less than twice the row's width in total.
    mutating func compactTail(after head: Self) {
        guard isSmallFragment else { return }
        if head.backingCount != head.count || backingCount >= head.count { makeEditable() }
    }

    mutating func makeEditable() {
        guard let fragment else { return }
        if !coversStorage {
            storage = Array(storage[fragment])
            smallGrowths = 0
        }
        bounds = nil
    }

    // Read fields directly from the slice. Copying a whole cell or keeping
    // its UTF-8 view across append adds reference counting per glyph.
    func project(_ limit: Int, into bytes: inout [UInt8]) {
        let visible = cells.prefix(limit)
        for index in visible.indices {
            let width = visible[index].width
            guard width != 0 else { continue }
            if visible[index].style.concealed {
                bytes.append(0x20)
                if width == 2 { bytes.append(0x20) }
            } else if visible[index].text.utf8.count <= 1 {
                bytes.append(visible[index].text.utf8.first ?? 0x20)
            } else {
                bytes.append(contentsOf: visible[index].text.utf8)
            }
        }
    }
}

extension Array where Element == LiveCell {
    // Keep a single mutable access to the array over the whole edit.
    mutating func eraseCells(in range: Range<Int>) {
        for index in range { self[index] = LiveCell() }
    }

    mutating func trimUnwrittenCells() {
        while let last, last.width == 1 && last.text.isEmpty { removeLast() }
    }

    mutating func appendGlyph(_ cell: LiveCell) {
        append(cell)
        if cell.width == 2 { append(LiveCell(width: 0, style: cell.style)) }
    }

    mutating func write(_ bytes: ArraySlice<UInt8>, at index: Int, style: LiveStyle) {
        if index > count {
            self += repeatElement(LiveCell(), count: index - count)
        }
        let overlap = Swift.min(bytes.count, count - index)
        for offset in 0..<overlap {
            let byte = bytes[bytes.startIndex + offset]
            self[index + offset] = LiveCell(text: String(Unicode.Scalar(byte)), style: style)
        }
        for byte in bytes.dropFirst(overlap) {
            append(LiveCell(text: String(Unicode.Scalar(byte)), style: style))
        }
    }
}
