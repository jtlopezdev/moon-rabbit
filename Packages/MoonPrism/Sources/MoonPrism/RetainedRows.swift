// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

// A displayed frame, a Find sample or a replay branch can share the ring.
// A write then copies the page directory and only the pages it touches.
struct RetainedRows<Row: Sendable>: Sendable, RandomAccessCollection {
    private static var pageSize: Int { 128 }
    let limit: Int
    private var pages = [[Row]]()
    private(set) var count = 0
    private var oldest = 0

    init(limit: Int) {
        self.limit = limit
    }

    var startIndex: Int { 0 }
    var endIndex: Int { count }

    // A pure viewport scroll shares the directory. No need to visit the
    // entire retained selection on each frame. Both buffers stay live.
    func sharesStorage(with other: Self) -> Bool {
        guard count == other.count, oldest == other.oldest, limit == other.limit else {
            return false
        }
        return pages.withUnsafeBufferPointer { current in
            other.pages.withUnsafeBufferPointer { current.baseAddress == $0.baseAddress }
        }
    }

    private func slot(_ position: Int) -> Int {
        let tail = limit - oldest
        return position < tail ? oldest + position : position - tail
    }

    subscript(position: Int) -> Row {
        get {
            let index = slot(position)
            return pages[index / Self.pageSize][index % Self.pageSize]
        }
        set {
            let index = slot(position)
            pages[index / Self.pageSize][index % Self.pageSize] = newValue
        }
    }

    mutating func append(_ row: Row) {
        guard limit > 0 else { return }
        let index = slot(count)
        let page = index / Self.pageSize
        let cell = index % Self.pageSize
        if page == pages.count {
            pages.append([])
            // Keep a short history cheap. Once past a page, allocate each
            // new page just once during sustained output or reflow.
            if page > 0 { pages[page].reserveCapacity(Swift.min(Self.pageSize, limit - index)) }
        }
        if cell == pages[page].count {
            pages[page].append(row)
        } else {
            pages[page][cell] = row
        }
        if count == limit {
            oldest = (oldest + 1) % limit
        } else {
            count += 1
        }
    }

    // Visit consecutive slots in the same page together, including the
    // partial pages on either side of a ring wrap.
    func forEachRow(_ visit: (Int, Row) -> Void) {
        var position = 0
        while position < count {
            let index = slot(position)
            let page = pages[index / Self.pageSize]
            let first = index % Self.pageSize
            let length = Swift.min(count - position, limit - index, Self.pageSize - first)
            for entry in first..<(first + length) {
                visit(position, page[entry])
                position += 1
            }
        }
    }

    // A contiguous prefix has the same slots at either limit. Only an
    // already wrapped ring needs to be linearized to change its modulus.
    func withLimit(_ limit: Int) -> Self {
        var result = Self(limit: limit)
        guard count > 0 else { return result }
        if oldest == 0 && count <= limit {
            result.pages = pages
            result.count = count
        } else {
            let first = Swift.max(0, count - limit)
            for position in first..<count { result.append(self[position]) }
        }
        return result
    }

    mutating func takeNewest(_ amount: Int, replacingWith blank: Row) -> [Row] {
        var rows = [Row]()
        rows.reserveCapacity(amount)
        // Vacated slots can be in the middle of a page. Release their text.
        for position in (count - amount)..<count {
            let index = slot(position)
            rows.append(pages[index / Self.pageSize][index % Self.pageSize])
            pages[index / Self.pageSize][index % Self.pageSize] = blank
        }
        count -= amount
        return rows
    }
}

extension RetainedRows {
    // Two completed rows often land together. Only extend the initialized
    // prefix of an existing page. Wraps, reused slots and page boundaries
    // follow the normal append rules.
    mutating func append(_ first: Row, _ second: Row) {
        let page = count / Self.pageSize
        let cell = count % Self.pageSize
        if oldest == 0, limit - count >= 2, cell + 1 < Self.pageSize, page < pages.count,
            pages[page].count == cell
        {
            Self.append(first, second, to: &pages[page])
            count += 2
        } else {
            append(first)
            append(second)
        }
    }

    private static func append(_ first: Row, _ second: Row, to page: inout [Row]) {
        page.append(first)
        page.append(second)
    }
}
