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
    private var positionRule: PositionRule
    fileprivate(set) var scrollback: Scrollback?
    // This trial supports only margins anchored at column zero.
    fileprivate var rightMargin: Int?
    fileprivate var printWidth: Int { rightMargin ?? board.columnCount }

    init(board: Board, row: Int, column: Int, wrap: WrapMode, scrollbackLimit: Int? = nil) {
        self.board = board
        self.row = row
        self.column = column
        self.wrap = wrap
        prefixes = PrintedPrefixes(height: board.rowCount)
        positionRule = scrollbackLimit == nil ? .ordinary : .positioned
        scrollback = scrollbackLimit.map { Scrollback(board: board, limit: $0) }
    }

    func reflow(columns: Int) throws -> ReflowPlan {
        guard let scrollback else { throw ScrollbackError.notRecorded }
        guard rightMargin == nil else { throw ResizeError.activeMargins }
        guard positionRule == .positioned else { throw ResizeError.requiresAddress }
        return ReflowPlan(
            source: scrollback.recordedRows(board: board), columns: columns,
            cursor: Cursor(row: row, column: column, pending: wrapPending))
    }

    func resized(board: Board, plan: ReflowPlan) -> Self {
        var result = self
        result.board = board
        result.scrollback = plan.scrollback
        result.row = plan.cursor.row
        result.column = plan.cursor.column
        result.wrapPending = plan.cursor.pending
        // A physical join in the new layout is not evidence of a print at that edge.
        result.prefixes.apply(.reflow(plan.mapping), wrapWidth: nil)
        return result
    }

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

extension Screen {
    /// Begin on the initial board with a zero-based cursor.
    public func stream(
        row: Int = 0, column: Int = 0, wrap: WrapMode = .saturating
    ) throws -> StreamState {
        guard initial.rows.indices.contains(row), initial.rows[row].indices.contains(column) else {
            throw ScreenError.invalidAddress
        }
        return StreamState(board: initial, row: row, column: column, wrap: wrap)
    }

    /// Feed one chunk of the supported ASCII grammar. A rejected chunk
    /// commits no edits or replies. Earlier successful chunks stand.
    public func feed(_ bytes: [UInt8], from state: StreamState) throws -> StreamStep {
        try requireOwned(state.board)
        var next = state
        let plan = try next.decode(bytes)
        var transfers = RowTransfers(
            scrollback: next.scrollback, departures: plan.departures.slots[...])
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
            guard let rule = positionRule.accepting(instruction, wrapPending: wrapPending)
            else { throw error }
            positionRule = rule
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
        let crossing = wrapPending ? printWidth : nil
        if let crossing {
            column = 0
            try advanceLine(.wrap(width: crossing), into: &plan, error: error)
        }
        append(.put(row: row, column: column, byte: value), into: &plan, wrappedAt: crossing)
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
            try advanceLine(.lineFeed, into: &plan, error: error)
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

    private mutating func advanceLine(
        _ cause: LineAdvance, into plan: inout ChunkPlan, error: StreamError
    ) throws {
        if cause == .lineFeed { prefixes.lineFeed() }
        if row == board.rowCount - 1 {
            guard printWidth == board.columnCount else { throw error }
            append(.deleteTopRow, into: &plan, removal: .automaticScroll)
        } else {
            row += 1
        }
        scrollback?.land(on: row, after: cause)
    }

    // Once emitted, a put at column zero cannot distinguish CR/LF from a wrap.
    private mutating func append(
        _ operation: ScreenOperation, into plan: inout ChunkPlan, wrappedAt: Int? = nil,
        removal: RowDeparture = .explicitDeletion
    ) {
        prefixes.apply(operation, wrapWidth: wrappedAt)
        scrollback?.apply(operation, removal: removal, departures: &plan.departures)
        plan.operations.append(operation)
    }
}
