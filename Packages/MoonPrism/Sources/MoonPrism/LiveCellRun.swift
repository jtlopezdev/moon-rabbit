// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// A contiguous part of one row allocation. Indices in a wrapped row are
/// local to the row, even if this run starts halfway through its backing.
struct LiveCellRun: Sendable {
    var storage: [LiveCell]

    // The live grid is bounded by LiveSize.maximumColumns. Keep the
    // bounds small because every retained row carries room for two runs.
    private var bounds: Range<UInt16>?
    // Nil denotes an editable row. Rejoining every fragment still records
    // the wrap boundary change for callers comparing layouts.
    private var fragment: Range<Int>? {
        get { bounds.map { Int($0.lowerBound)..<Int($0.upperBound) } }
        set { bounds = newValue.map { UInt16($0.lowerBound)..<UInt16($0.upperBound) } }
    }

    init(_ storage: [LiveCell]) { self.storage = storage }

    var count: Int { fragment?.count ?? storage.count }
    var cells: ArraySlice<LiveCell> { storage[fragment ?? storage.indices] }

    subscript(column: Int) -> LiveCell { storage[(fragment?.lowerBound ?? 0) + column] }

    func portion(_ range: Range<Int>) -> Self {
        var part = self
        let start = (fragment?.lowerBound ?? 0) + range.lowerBound
        part.fragment = start..<(start + range.count)
        return part
    }

    // A buffer identity is stronger than Swift String equality, which can
    // fold different UTF-8 spellings. Neither address escapes the two reads.
    private func sharesBuffer(with other: Self) -> Bool {
        storage.withUnsafeBufferPointer { current in
            other.storage.withUnsafeBufferPointer { current.baseAddress == $0.baseAddress }
        }
    }

    func sharesLayout(with other: Self) -> Bool {
        bounds == other.bounds && count == other.count && sharesBuffer(with: other)
    }

    // A small surviving fragment must not pin a much larger evicted row.
    var isSmallFragment: Bool { storage.count > 4 * count }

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
        if head.storage.count != head.count || storage.count >= head.count { makeEditable() }
    }

    mutating func makeEditable() {
        guard let fragment else { return }
        if fragment != storage.indices { storage = Array(storage[fragment]) }
        self.fragment = nil
    }

    // Keep each glyph's original spelling and mask by cell width.
    func project(_ limit: Int, into bytes: inout [UInt8]) {
        for cell in cells.prefix(limit) where cell.width != 0 {
            if cell.style.concealed {
                bytes.append(0x20)
                if cell.width == 2 { bytes.append(0x20) }
            } else if cell.text.utf8.count <= 1 {
                bytes.append(cell.text.utf8.first ?? 0x20)
            } else {
                bytes.append(contentsOf: cell.text.utf8)
            }
        }
    }
}
