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
        return StreamState(
            board: initial, row: 0, column: 0, wrap: .delayed, scrollbackLimit: scrollbackLimit)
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
    let mask: [Bool]?
    let length: Int
    let joined: Bool
}

// The board stores spaces for both blanks and printed spaces. Deleting the
// rightmost glyph can expose a gap anywhere before it, so length alone fails.
private struct LiveRow: Sendable {
    var written: [Bool]
    var joined = false

    static func restoring(_ row: RetainedRow, blank: LiveRow) -> LiveRow {
        let mask =
            row.bytes.isEmpty
            ? blank.written : row.written + blank.written.dropFirst(row.bytes.count)
        return LiveRow(written: mask, joined: row.joined)
    }

    // A reflow boundary can land inside an unwritten gap before a later glyph.
    func shape(continued: Bool) -> RowShape {
        let length = continued ? written.count : (written.lastIndex(of: true) ?? -1) + 1
        let used = written.prefix(length)
        let mask = used.contains(false) ? Array(used) : nil
        return RowShape(mask: mask, length: length, joined: joined)
    }
}

struct Scrollback: Sendable {
    private let blank: LiveRow
    private var live: [LiveRow]
    private var history: RetainedRows<RetainedRow>
    // Height may drop untouched initial rows below the first. Width must
    // preserve those hard breaks and can reuse only geometry-created padding.
    private var unused: Int
    private var padding = 0

    init(board: Board, limit: Int) {
        unused = board.rowCount - 1
        history = RetainedRows(limit: limit)
        blank = LiveRow(written: Array(repeating: false, count: board.columnCount))
        live = Array(repeating: blank, count: board.rowCount)
    }

    mutating func land(on row: Int, after cause: LineAdvance) {
        occupy(row)
        live[row].joined = cause == .wrap(width: blank.written.count)
    }

    private mutating func removeTopRow(_ cause: RowDeparture) -> RowShape? {
        let first = live.removeFirst()
        live.append(blank)
        padding = 0
        unused = 0
        if cause == .automaticScroll {
            return history.limit == 0 ? nil : first.shape(continued: live[0].joined)
        }
        live[0].joined = false
        return nil
    }

    mutating func apply(
        _ edit: ScreenOperation, removal: RowDeparture, departures: inout RowDepartures
    ) {
        switch edit {
        case .put(let row, let column, _):
            occupy(row)
            live[row].written[column] = true
        case .erase(let row):
            live[row].written = blank.written
            breakAfter(row)
        case .deleteCharacter(let row, let column):
            live[row].written.remove(at: column)
            live[row].written.append(false)
            breakAfter(row)
        case .reflow:
            preconditionFailure("Reflow replaces the recording as a whole")
        case .deleteTopRow:
            departures.append(removeTopRow(removal), limit: history.limit)
        }
    }

    private mutating func occupy(_ row: Int) {
        unused = min(unused, live.count - row - 1)
        padding = min(padding, unused)
    }

    private mutating func breakAfter(_ row: Int) {
        occupy(row)
        if row + 1 < live.count { live[row + 1].joined = false }
    }

    mutating func retain(_ cells: [UInt8], shape: RowShape) {
        history.append(RetainedRow(cells, shape: shape))
    }

    private func shape(at index: Int) -> RowShape {
        let continued = index + 1 < live.count && live[index + 1].joined
        return live[index].shape(continued: continued)
    }

    func recordedRows(board: Board) -> RecordedRows {
        var rows = Array(history)
        for index in live.indices {
            rows.append(RetainedRow(board.rows[index], shape: shape(at: index)))
        }
        trimUnwrittenSuffixes(in: &rows)
        return RecordedRows(
            rows: rows, columns: board.columnCount, height: live.count, historyLimit: history.limit,
            padding: padding, unused: unused)
    }

    init(rows: RecordedRows) {
        padding = rows.padding
        unused = rows.unused
        let columns = rows.columns
        let empty = LiveRow(written: Array(repeating: false, count: columns))
        blank = empty
        history = RetainedRows(limit: rows.historyLimit)
        for row in rows.rows.dropLast(rows.height) { history.append(row) }
        live = rows.rows.suffix(rows.height).map { LiveRow.restoring($0, blank: empty) }
    }

    func export(board: Board, byteLimit: Int) throws -> [UInt8] {
        var document = ExportBytes(limit: byteLimit)
        for row in history {
            try document.append(row.bytes[...], joined: row.joined, gaps: row.trailingGaps)
        }
        for index in live.indices {
            let shape = shape(at: index)
            let gaps = shape.mask?[...].trailingGaps ?? 0
            try document.append(
                board.rows[index].prefix(shape.length), joined: shape.joined, gaps: gaps)
        }
        return try document.finish()
    }
}

extension Scrollback {
    func resize(rows: Int, board: Board, cursor: Cursor) -> ReflowPlan {
        let change = HeightChange(
            from: live.count, to: rows, unused: unused, history: history.count)
        var next = self
        let cells = next.moveRows(change, board: board)
        let mapping = Reflow(
            columns: board.columnCount, rows: rows, movement: .shift(change.offset))
        return ReflowPlan(
            cells: cells, scrollback: next, cursor: change.place(cursor), mapping: mapping)
    }

    private mutating func moveRows(_ change: HeightChange, board: Board) -> [[UInt8]] {
        let returning = history.takeNewest(
            change.restored, replacingWith: RetainedRow(bytes: [], joined: false, mask: nil))
        // Keep at most the budget's worth of departing rows, in screen order.
        for row in (0..<change.kept.lowerBound).suffix(history.limit) {
            retain(board.rows[row], shape: shape(at: row))
        }
        let dropped = live.count - change.kept.upperBound
        unused = unused - dropped + change.fill
        padding = max(0, padding - dropped) + change.fill

        var masks = returning.map { LiveRow.restoring($0, blank: blank) }
        masks.append(contentsOf: live[change.kept])
        masks += repeatElement(blank, count: change.fill)
        live = masks

        let empty = Array(repeating: UInt8(32), count: board.columnCount)
        var cells = returning.map { $0.cells(fillingWith: empty) }
        cells.append(contentsOf: board.rows[change.kept])
        cells += repeatElement(empty, count: change.fill)
        return cells
    }
}
