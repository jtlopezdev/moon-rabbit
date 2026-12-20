// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

// Branching copies only the page directory and the changed pages. Growing
// the board takes the newest rows even after the ring has wrapped.
struct RetainedRows: Sendable, RandomAccessCollection {
    private static let pageSize = 128
    let limit: Int
    private var pages = [[RetainedRow]]()
    private(set) var count = 0
    private var oldest = 0

    init(limit: Int) {
        self.limit = limit
    }

    var startIndex: Int { 0 }
    var endIndex: Int { count }

    private func slot(_ position: Int) -> Int {
        let tail = limit - oldest
        return position < tail ? oldest + position : position - tail
    }

    subscript(position: Int) -> RetainedRow {
        let index = slot(position)
        return pages[index / Self.pageSize][index % Self.pageSize]
    }

    mutating func append(_ row: RetainedRow) {
        let index = slot(count)
        let page = index / Self.pageSize
        let cell = index % Self.pageSize
        if page == pages.count { pages.append([]) }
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

    mutating func takeNewest(_ amount: Int) -> [RetainedRow] {
        let rows = Array(suffix(amount))
        // Vacated slots can be in the middle of a page. Release their text.
        for position in (count - amount)..<count {
            let index = slot(position)
            pages[index / Self.pageSize][index % Self.pageSize] = RetainedRow(
                bytes: [], joined: false, mask: nil)
        }
        count -= amount
        return rows
    }
}
