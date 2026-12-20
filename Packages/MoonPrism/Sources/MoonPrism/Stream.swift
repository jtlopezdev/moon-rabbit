// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// The offending byte's zero-based offset is relative to this feed.
public enum StreamError: Error, Equatable {
    case invalidByte(offset: Int, byte: UInt8)
}

/// Choose the effect of printing past the last column for this stream.
public enum WrapMode: Sendable, Equatable {
    /// Repeated writes replace the last cell.
    case saturating
    /// A write to the last cell makes the next printable byte start a new line.
    case delayed
}

/// A branchable continuation. Saving only the board loses cursor moves,
/// a pending wrap and partially received control sequences.
public struct StreamState: Sendable {
    public fileprivate(set) var board: Board
    public fileprivate(set) var row: Int
    public fileprivate(set) var column: Int
    public let wrap: WrapMode
    /// The cursor is on a written rightmost cell awaiting the next printable byte.
    public fileprivate(set) var wrapPending = false
    fileprivate var parser = Parser.ground
    fileprivate var prefixes: PrintedPrefixes
    var scrollback: Scrollback?
    // This trial supports only margins anchored at column zero.
    fileprivate var rightMargin: Int?
    fileprivate var printWidth: Int { rightMargin ?? board.columnCount }

    /// Where did the first `prefixLength` cells of this row begin?
    /// Both the origin and the spelling belong to this particular continuation.
    public func lineStart(row: Int, prefixLength: Int) throws -> LineStart {
        try validate(row: row, length: prefixLength)
        return prefixes.start(row: row, length: prefixLength)
    }

    /// What followed the first `prefixLength` cells of this row?
    public func lineEnding(row: Int, prefixLength: Int) throws -> LineEnding {
        try validate(row: row, length: prefixLength)
        return prefixes.ending(row: row, length: prefixLength, cells: board.rows[row])
    }

    private func validate(row: Int, length: Int) throws {
        guard board.rows.indices.contains(row), (1...board.columnCount).contains(length)
        else { throw ScreenError.invalidAddress }
    }
}

/// An ordered observation. A reply describes bytes for the host to deliver.
public enum StreamEvent: Sendable, Equatable {
    case edit(Edit)
    case reply([UInt8])
}

public struct StreamStep: Sendable {
    public let state: StreamState
    public let events: [StreamEvent]

    /// The evidence a watch needs when following across this step.
    public var edits: [Edit] {
        events.compactMap { event in
            guard case .edit(let edit) = event else { return nil }
            return edit
        }
    }
}

extension Screen {
    /// Begin on the initial board with a zero-based cursor.
    public func stream(
        row: Int = 0, column: Int = 0, wrap: WrapMode = .saturating
    ) throws -> StreamState {
        guard initial.rows.indices.contains(row), initial.rows[row].indices.contains(column) else {
            throw ScreenError.invalidAddress
        }
        return StreamState(
            board: initial, row: row, column: column, wrap: wrap,
            prefixes: PrintedPrefixes(height: initial.rowCount))
    }

    /// Feed one chunk of the supported ASCII grammar. A rejected chunk
    /// commits no edits or replies. Earlier successful chunks stand.
    public func feed(_ bytes: [UInt8], from state: StreamState) throws -> StreamStep {
        try requireOwned(state.board)
        var next = state
        let plan = try next.decode(bytes)
        var transfers = RowTransfers(scrollback: next.scrollback, departures: plan.departures[...])
        let result = try apply(plan.operations, to: state.board, transfers: &transfers)
        next.scrollback = transfers.scrollback
        next.board = result.board
        return StreamStep(state: next, events: plan.events(for: result.edits))
    }
}

// Parsing and cursor motion depend only on the saved continuation and bytes.
// An invalid suffix discards this local plan before the screen assigns identities.
extension StreamState {
    fileprivate mutating func decode(_ bytes: [UInt8]) throws -> ChunkPlan {
        var plan = ChunkPlan()
        for (offset, byte) in bytes.enumerated() {
            let error = StreamError.invalidByte(offset: offset, byte: byte)
            guard let parsed = parser.accepting(byte) else { throw error }
            parser = parsed.parser
            guard let instruction = parsed.instruction else { continue }
            try scrollback?.validate(instruction, pending: wrapPending, error: error)
            try planInstruction(instruction, into: &plan, error: error)
        }
        return plan
    }

    private mutating func planInstruction(
        _ instruction: Instruction, into plan: inout ChunkPlan, error: StreamError
    ) throws {
        switch instruction {
        case .print(let value):
            try write(value, into: &plan, error: error)
        case .move(let motion):
            try move(motion, into: &plan, error: error)
        case .margin(let change):
            try setMargin(change, error: error)
        case .edit(let change):
            wrapPending = false
            prefixes.interrupt()
            append(try operation(for: change, error: error), into: &plan)
        case .report:
            let reply = "\u{1b}[\(row + 1);\(column + 1)R"
            plan.replies.append((plan.operations.count, Array(reply.utf8)))
        }
    }

    private mutating func write(
        _ value: UInt8, into plan: inout ChunkPlan, error: StreamError
    ) throws {
        if wrapPending {
            column = 0
            try advanceLine(into: &plan, error: error)
        }
        append(.put(row: row, column: column, byte: value), into: &plan)
        wrapPending = wrap == .delayed && column == printWidth - 1
        column = min(column + 1, printWidth - 1)
    }

    private mutating func setMargin(_ change: MarginChange, error: StreamError) throws {
        wrapPending = false
        prefixes.interrupt()
        switch change {
        case .enable:
            rightMargin = printWidth
        case .disable:
            rightMargin = nil
        case .right(let width):
            guard rightMargin != nil, width > 1, width <= board.columnCount else { throw error }
            rightMargin = width
            row = 0
            column = 0
        }
    }

    private mutating func move(
        _ motion: CursorMotion, into plan: inout ChunkPlan, error: StreamError
    ) throws {
        wrapPending = false
        switch motion {
        case .carriageReturn:
            column = 0
        case .lineFeed:
            prefixes.lineFeed()
            try advanceLine(into: &plan, error: error)
        case .position(let r, let c):
            guard r < board.rowCount, c < printWidth else { throw error }
            prefixes.interrupt()
            row = r
            column = c
        }
    }

    private func operation(for change: ScreenChange, error: StreamError) throws -> ScreenOperation {
        guard printWidth == board.columnCount else { throw error }
        switch change {
        case .erase: return .erase(row: row)
        case .deleteCharacter: return .deleteCharacter(row: row, column: column)
        case .deleteTopRow:
            guard row == 0 else { throw error }
            return .deleteTopRow
        }
    }

    private mutating func advanceLine(into plan: inout ChunkPlan, error: StreamError) throws {
        if row == board.rowCount - 1 {
            guard printWidth == board.columnCount else { throw error }
            append(.deleteTopRow, into: &plan, scrolling: true)
        } else {
            row += 1
        }
        let joined = wrapPending && printWidth == board.columnCount
        scrollback?.land(on: row, joined: joined)
    }

    // Once emitted, a put at column zero cannot distinguish CR/LF from a wrap.
    private mutating func append(
        _ operation: ScreenOperation, into plan: inout ChunkPlan, scrolling: Bool = false
    ) {
        prefixes.apply(operation, wrapWidth: wrapPending ? printWidth : nil)
        scrollback?.apply(operation, scrolling: scrolling, departures: &plan.departures)
        plan.operations.append(operation)
    }
}

private struct ChunkPlan {
    var operations = [ScreenOperation]()
    // For a recording, one entry per top-row removal in order. Nil means discard.
    var departures = [RowShape?]()
    // Count preceding edits so two replies at the same cut retain their order.
    var replies = [(after: Int, bytes: [UInt8])]()

    func events(for edits: [Edit]) -> [StreamEvent] {
        var events = [StreamEvent]()
        events.reserveCapacity(edits.count + replies.count)
        var start = 0
        for reply in replies {
            events.append(contentsOf: edits[start..<reply.after].lazy.map(StreamEvent.edit))
            events.append(.reply(reply.bytes))
            start = reply.after
        }
        events.append(contentsOf: edits[start...].lazy.map(StreamEvent.edit))
        return events
    }
}
