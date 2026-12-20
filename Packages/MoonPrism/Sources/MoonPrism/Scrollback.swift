// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// Failures in starting a recording or requesting its complete retained bytes.
public enum ScrollbackError: Error, Equatable {
    case invalidLimit, requiresBlankScreen, notRecorded, exceedsLimit
}

extension Screen {
    /// Interpret an initially unwritten screen with delayed wrap and a bounded
    /// number of preceding physical rows. Zero retains only the live rows.
    /// After setting a margin width or toggling margins with wrap pending,
    /// position the cursor explicitly before any non-margin instruction.
    public func stream(scrollbackLimit: Int) throws -> StreamState {
        guard scrollbackLimit >= 0 else { throw ScrollbackError.invalidLimit }
        guard initial.rows.joined().allSatisfy({ $0 == 32 }) else {
            throw ScrollbackError.requiresBlankScreen
        }
        var state = try stream(wrap: .delayed)
        state.scrollback = Scrollback(board: initial, limit: scrollbackLimit)
        return state
    }
}

extension StreamState {
    /// Export the retained history and live screen as UTF-8. The limit counts
    /// separators and the final LF. A refusal never returns a partial document.
    public func scrollbackExport(byteLimit: Int) throws -> [UInt8] {
        guard byteLimit >= 0 else { throw ScrollbackError.invalidLimit }
        guard let scrollback else { throw ScrollbackError.notRecorded }
        return try scrollback.export(board: board, byteLimit: byteLimit)
    }
}

// Pair planned row metadata with actual outgoing cells during commit.
// Explicit deletion consumes its entry without adding anything to history.
struct RowTransfers {
    var scrollback: Scrollback?
    var departures: ArraySlice<RowShape?> = []

    mutating func remove(_ cells: [UInt8]) {
        guard scrollback != nil else { return }
        if let shape = departures.removeFirst() { scrollback?.retain(cells, shape: shape) }
    }
}

struct RowShape: Sendable {
    let length: Int
    let joined: Bool
}

// The board stores spaces for both blanks and printed spaces. Deleting the
// rightmost glyph can expose a gap anywhere before it, so length alone fails.
private struct LiveRow: Sendable {
    var written: [Bool]
    var joined = false

    var shape: RowShape {
        RowShape(length: (written.lastIndex(of: true) ?? -1) + 1, joined: joined)
    }
}

private struct RetainedRow: Sendable {
    let bytes: [UInt8]
    let joined: Bool
}

// Branching copies only the page directory and the changed page, even when
// a one-byte feed evicts a row from a long history.
private struct RetainedRows: Sendable {
    private static let pageSize = 128
    private let limit: Int
    private var pages = [[RetainedRow]]()
    private var count = 0
    private var oldest = 0

    init(limit: Int) {
        self.limit = limit
    }

    mutating func append(_ cells: [UInt8], shape: RowShape) {
        guard limit > 0 else { return }
        let row = RetainedRow(bytes: Array(cells.prefix(shape.length)), joined: shape.joined)
        let size = Self.pageSize
        if count < limit {
            if count.isMultiple(of: size) { pages.append([]) }
            pages[count / size].append(row)
            count += 1
        } else {
            pages[oldest / size][oldest % size] = row
            oldest = (oldest + 1) % limit
        }
    }

    func export(into document: inout ExportBytes) throws {
        for range in [oldest..<count, 0..<oldest] {
            for index in range {
                let row = pages[index / Self.pageSize][index % Self.pageSize]
                try document.append(row.bytes[...], joined: row.joined)
            }
        }
    }
}

struct Scrollback: Sendable {
    private let blank: LiveRow
    private var live: [LiveRow]
    private var history: RetainedRows
    private var needsPosition = false

    init(board: Board, limit: Int) {
        history = RetainedRows(limit: limit)
        blank = LiveRow(written: Array(repeating: false, count: board.columnCount))
        live = Array(repeating: blank, count: board.rowCount)
    }

    // Some terminals home on a margin change, others preserve the position.
    // Require an explicit address before relying on the resulting cursor.
    mutating func validate(_ instruction: Instruction, pending: Bool, error: StreamError) throws {
        switch instruction {
        case .move(.position): needsPosition = false
        case .margin(.right): needsPosition = true
        case .margin: needsPosition = needsPosition || pending
        default: if needsPosition { throw error }
        }
    }

    mutating func land(on row: Int, joined: Bool) {
        live[row].joined = joined
    }

    private mutating func removeTopRow(scrolling: Bool) -> RowShape? {
        let first = live.removeFirst()
        live.append(blank)
        if scrolling { return first.shape }
        live[0].joined = false
        return nil
    }

    mutating func apply(
        _ edit: ScreenOperation, scrolling: Bool, departures: inout [RowShape?]
    ) {
        switch edit {
        case .put(let row, let column, _):
            live[row].written[column] = true
        case .erase(let row):
            live[row].written = blank.written
            breakAfter(row)
        case .deleteCharacter(let row, let column):
            live[row].written.remove(at: column)
            live[row].written.append(false)
            breakAfter(row)
        case .deleteTopRow:
            departures.append(removeTopRow(scrolling: scrolling))
        }
    }

    private mutating func breakAfter(_ row: Int) {
        if row + 1 < live.count { live[row + 1].joined = false }
    }

    mutating func retain(_ cells: [UInt8], shape: RowShape) {
        history.append(cells, shape: shape)
    }

    func export(board: Board, byteLimit: Int) throws -> [UInt8] {
        var document = ExportBytes(limit: byteLimit)
        try history.export(into: &document)
        for (row, cells) in zip(live, board.rows) {
            try document.append(cells.prefix(row.shape.length), joined: row.joined)
        }
        return try document.finish()
    }
}

private struct ExportBytes {
    let limit: Int
    private var hasRow = false
    private var bytes = [UInt8]()

    init(limit: Int) {
        self.limit = limit
    }

    mutating func append(_ cells: ArraySlice<UInt8>, joined: Bool) throws {
        if hasRow && !joined { try newline() }
        guard cells.count <= limit - bytes.count else { throw ScrollbackError.exceedsLimit }
        bytes += cells
        hasRow = true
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
