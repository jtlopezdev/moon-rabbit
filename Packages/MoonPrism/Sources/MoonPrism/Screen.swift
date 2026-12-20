// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// Invalid input leaves the board and the owner's next node number unchanged.
public enum ScreenError: Error, Equatable {
    case invalidShape, invalidByte, invalidAddress, foreignScreen, exhausted
}

/// An edit on zero-based cells. Printing is limited to printable ASCII.
public enum ScreenOperation: Sendable, Equatable {
    case put(row: Int, column: Int, byte: UInt8)
    /// Shift the suffix left one cell and insert a new space at the end.
    case deleteCharacter(row: Int, column: Int)
    /// Replace every cell in the row with a fresh space.
    case erase(row: Int)
    /// Shift all remaining rows up and append one blank row.
    case deleteTopRow
    /// Only a stream resize produces this edit. Keep its coordinate evidence
    /// indirect so ordinary writes do not pay for the larger payload.
    indirect case reflow(Reflow)
}

private final class Scope: Sendable {}

/// A point in one screen's edit history. Equal contents do not imply equal cuts.
public struct Cut: Sendable, Equatable {
    fileprivate let scope: Scope
    /// Allocated in commit order across all branches of this screen.
    public let node: UInt64
    /// Number of edits from the initial board along this branch.
    public let depth: UInt64

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.scope === rhs.scope && lhs.node == rhs.node
    }
}

/// Evidence issued by the screen for exactly one applied operation.
public struct Edit: Sendable, Equatable {
    public let from: Cut
    public let to: Cut
    public let operation: ScreenOperation

    fileprivate init(from: Cut, to: Cut, operation: ScreenOperation) {
        self.from = from
        self.to = to
        self.operation = operation
    }
}

/// A nonempty rectangular value. A saved board can start a new branch.
public struct Board: Sendable, Equatable {
    public fileprivate(set) var rows: [[UInt8]]
    public fileprivate(set) var at: Cut
    public var rowCount: Int { rows.count }
    public var columnCount: Int { rows[0].count }

    fileprivate init(rows: [[UInt8]], at: Cut) {
        self.rows = rows
        self.at = at
    }

    fileprivate mutating func advance(
        _ operation: ScreenOperation, node: UInt64, transfers: inout RowTransfers
    ) throws -> Edit {
        switch operation {
        case .put(let row, let column, let byte):
            try put(byte, row: row, column: column)
        case .deleteCharacter(let row, let column):
            try validate(row: row, column: column)
            rows[row].remove(at: column)
            rows[row].append(32)
        case .erase(let row):
            try validate(row: row)
            rows[row] = Array(repeating: 32, count: columnCount)
        case .reflow:
            throw ResizeError.requiresStream
        case .deleteTopRow:
            let width = columnCount
            transfers.remove(rows.removeFirst())
            rows.append(Array(repeating: 32, count: width))
        }
        let from = at
        at = Cut(scope: from.scope, node: node, depth: from.depth + 1)
        return Edit(from: from, to: at, operation: operation)
    }

    private mutating func put(_ byte: UInt8, row: Int, column: Int) throws {
        try validate(row: row, column: column)
        guard (32...126).contains(byte) else { throw ScreenError.invalidByte }
        rows[row][column] = byte
    }

    private func validate(row: Int) throws {
        guard rows.indices.contains(row) else { throw ScreenError.invalidAddress }
    }

    private func validate(row: Int, column: Int) throws {
        try validate(row: row)
        guard rows[row].indices.contains(column) else { throw ScreenError.invalidAddress }
    }
}

/// Serial owner of one edit history. Retain only the boards and paths you need.
public final class Screen {
    public let initial: Board
    private var lastNode: UInt64 = 0

    /// Accept equal-width, nonempty rows of printable ASCII.
    public init(rows: [[UInt8]]) throws {
        guard let first = rows.first, !first.isEmpty, rows.allSatisfy({ $0.count == first.count })
        else {
            throw ScreenError.invalidShape
        }
        guard rows.joined().allSatisfy({ (32...126).contains($0) }) else {
            throw ScreenError.invalidByte
        }
        initial = Board(rows: rows, at: Cut(scope: Scope(), node: 0, depth: 0))
    }

    /// Each successful call creates a distinct child, even for an identical write.
    public func apply(_ operation: ScreenOperation, to board: Board) throws -> (
        board: Board, edit: Edit
    ) {
        let result = try apply([operation], to: board)
        return (result.board, result.edits[0])
    }

    /// Change the height without rewrapping physical rows.
    public func resize(rows: Int, from state: StreamState) throws -> StreamStep {
        try requireOwned(state.board)
        guard rows != state.board.rowCount else {
            return StreamStep(state: state, events: [])
        }
        guard rows > 0, rows <= Int(UInt16.max) else { throw ResizeError.invalidRows }
        let plan = try state.recordingForResize().resize(
            rows: rows, board: state.board, cursor: state.cursor)
        return try commit(plan, from: state)
    }

    /// Reflow retained and visible rows at a new width, keeping the same height.
    public func resize(columns: Int, from state: StreamState) throws -> StreamStep {
        try resize(columns: columns, rows: state.board.rowCount, from: state)
    }

    /// Commit a single observed geometry. No intermediate rectangle can evict text.
    public func resize(columns: Int, rows: Int, from state: StreamState) throws -> StreamStep {
        guard columns != state.board.columnCount else {
            return try resize(rows: rows, from: state)
        }
        try requireOwned(state.board)
        guard (1...Int(UInt16.max)).contains(columns) else { throw ResizeError.invalidColumns }
        guard rows == state.board.rowCount || (1...Int(UInt16.max)).contains(rows) else {
            throw ResizeError.invalidRows
        }
        let plan = try ReflowPlan(
            source: state.recordingForResize().recordedRows(board: state.board),
            columns: columns, height: rows, cursor: state.cursor)
        return try commit(plan, from: state)
    }

    private func commit(_ plan: ReflowPlan, from state: StreamState) throws -> StreamStep {
        guard lastNode < UInt64.max else { throw ScreenError.exhausted }
        let from = state.board.at
        let to = Cut(scope: from.scope, node: lastNode + 1, depth: from.depth + 1)
        let board = Board(rows: plan.cells, at: to)
        let edit = Edit(from: from, to: to, operation: .reflow(plan.mapping))
        lastNode = to.node
        return StreamStep(state: state.resized(board: board, plan: plan), events: [.edit(edit)])
    }

    func requireOwned(_ board: Board) throws {
        guard board.at.scope === initial.at.scope else { throw ScreenError.foreignScreen }
    }

    func apply(_ operations: [ScreenOperation], to board: Board) throws -> (
        board: Board, edits: [Edit]
    ) {
        var transfers = RowTransfers()
        return try apply(operations, to: board, transfers: &transfers)
    }

    // The parser commits once per chunk. Reserve node numbers only after validation.
    func apply(
        _ operations: [ScreenOperation], to board: Board, transfers: inout RowTransfers
    ) throws -> (
        board: Board, edits: [Edit]
    ) {
        try requireOwned(board)
        guard UInt64(operations.count) <= UInt64.max - lastNode else { throw ScreenError.exhausted }

        var next = board
        var node = lastNode
        let edits = try operations.map { operation in
            node += 1
            return try next.advance(operation, node: node, transfers: &transfers)
        }
        precondition(transfers.departures.isEmpty)
        lastNode = node
        return (next, edits)
    }
}
