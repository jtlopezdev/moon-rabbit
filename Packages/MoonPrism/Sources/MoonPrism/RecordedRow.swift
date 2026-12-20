// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct RetainedRow: Sendable {
    let bytes: [UInt8]
    let joined: Bool
    // Dense rows need no second array. Reflow can return sparse rows to the board.
    let mask: [Bool]?

    init(_ cells: [UInt8], shape: RowShape) {
        bytes = Array(cells.prefix(shape.length))
        joined = shape.joined
        mask = shape.mask
    }

    init(bytes: [UInt8], joined: Bool, mask: [Bool]?) {
        self.bytes = bytes
        self.joined = joined
        self.mask = mask
    }

    func cells(fillingWith blank: [UInt8]) -> [UInt8] {
        if bytes.isEmpty { return blank }
        return bytes + blank.dropFirst(bytes.count)
    }

    var written: [Bool] { mask ?? Array(repeating: true, count: bytes.count) }
}

extension ArraySlice where Element == Bool {
    var trailingGaps: Int {
        guard last == false else { return 0 }
        return endIndex - ((lastIndex(of: true).map { $0 + 1 }) ?? startIndex)
    }
}

extension RetainedRow {
    var trailingGaps: Int { mask?[...].trailingGaps ?? 0 }
}

// A gap can span multiple physical rows. Keep it only if there is still a
// later written cell on the same logical line, even across the history edge.
func trimUnwrittenSuffixes(in rows: inout [RetainedRow]) {
    var hasSuccessor = false
    for index in rows.indices.reversed() {
        let row = rows[index]
        if !hasSuccessor && row.trailingGaps > 0 {
            let length = row.bytes.count - row.trailingGaps
            rows[index] = RetainedRow(
                bytes: Array(row.bytes.prefix(length)), joined: row.joined,
                mask: row.mask.map { Array($0.prefix(length)) })
        }
        hasSuccessor = row.joined && (hasSuccessor || !rows[index].bytes.isEmpty)
    }
}

struct ExportBytes {
    let limit: Int
    private var pendingGaps = 0
    private var hasRow = false
    private var bytes = [UInt8]()

    init(limit: Int) {
        self.limit = limit
    }

    mutating func append(_ cells: ArraySlice<UInt8>, joined: Bool, gaps: Int) throws {
        if hasRow && !joined {
            pendingGaps = 0
            try newline()
        }
        hasRow = true
        let count = cells.count - gaps
        guard count > 0 else {
            pendingGaps += gaps
            return
        }
        guard pendingGaps <= limit - bytes.count - count else { throw ScrollbackError.exceedsLimit }
        if pendingGaps > 0 { bytes += repeatElement(32, count: pendingGaps) }
        bytes += cells.prefix(count)
        pendingGaps = gaps
    }

    mutating func finish() throws -> [UInt8] {
        if !bytes.isEmpty { try newline() }
        return bytes
    }

    private mutating func newline() throws {
        guard bytes.count < limit else { throw ScrollbackError.exceedsLimit }
        bytes.append(10)
    }
}
