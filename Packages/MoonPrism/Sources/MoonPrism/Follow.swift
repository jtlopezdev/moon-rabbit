// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

extension Board {
    /// Track the original writes within a nonempty, zero-based span on one row.
    public func watch(row: Int, columns: Range<Int>) throws -> Watch {
        guard rows.indices.contains(row), !columns.isEmpty,
            columns.lowerBound >= 0, columns.upperBound <= columnCount
        else { throw ScreenError.invalidAddress }
        return Watch(at: at, row: row, columns: columns)
    }
}

/// The fate of the original occurrence at the requested cut.
public enum Continuity: Sendable, Equatable {
    /// All original cells survived, possibly at new coordinates.
    case live(Watch)
    /// The first destructive edit, including an identical overwrite.
    case lost(by: Edit)
    /// The first gap between an expected cut and the supplied evidence.
    case unknown(from: Cut, to: Cut)
}

/// Positions of the original cells on a specific board. No board or history is retained.
public struct Watch: Sendable, Equatable {
    /// One contiguous fragment, with zero-based coordinates.
    public struct Span: Sendable, Equatable {
        public fileprivate(set) var row: Int
        public fileprivate(set) var columns: Range<Int>

        fileprivate mutating func deleteCharacter(at column: Int) -> Bool {
            if column < columns.lowerBound {
                columns = (columns.lowerBound - 1)..<(columns.upperBound - 1)
                return true
            }
            return !columns.contains(column)
        }
    }

    public private(set) var at: Cut
    // The ordinary one-row watch needs no array allocation.
    private var first: Span
    private var rest = [Span]()

    /// The first fragment's row. After reflow, use spans to see the entire occurrence.
    public var row: Int { first.row }
    /// The first fragment's columns.
    public var columns: Range<Int> { first.columns }
    /// All fragments in the order of the original cells.
    public var spans: [Span] { [first] + rest }

    fileprivate init(at: Cut, row: Int, columns: Range<Int>) {
        self.at = at
        first = Span(row: row, columns: columns)
    }

    /// Check the entire path before blaming any edit. Even a destructive
    /// prefix could belong to a sibling of the requested target.
    public func follow(to target: Cut, via path: [Edit]) -> Continuity {
        var expected = at
        for edit in path {
            guard edit.from == expected else { return .unknown(from: expected, to: edit.from) }
            expected = edit.to
        }
        guard expected == target else { return .unknown(from: expected, to: target) }

        var next = self
        for edit in path {
            guard next.advance(through: edit.operation) else { return .lost(by: edit) }
        }
        next.at = target
        return .live(next)
    }

    private mutating func advance(through operation: ScreenOperation) -> Bool {
        switch operation {
        case .put(let r, let c, _):
            return update { $0.row != r || !$0.columns.contains(c) }
        case .erase(let r):
            return update { $0.row != r }
        case .deleteCharacter(let r, let c):
            return update { $0.row != r || $0.deleteCharacter(at: c) }
        case .deleteTopRow:
            return update {
                $0.row -= 1
                return $0.row >= 0
            }
        case .reflow(let layout):
            return reflow(layout)
        }
    }

    private mutating func update(_ survives: (inout Span) -> Bool) -> Bool {
        guard survives(&first) else { return false }
        for index in rest.indices {
            guard survives(&rest[index]) else { return false }
        }
        return true
    }

    private mutating func reflow(_ layout: Reflow) -> Bool {
        switch layout.movement {
        case .shift(let offset):
            return update {
                $0.row += offset
                return (0..<layout.rows).contains($0.row)
            }
        case .wrap(let origins):
            return rewrap(origins: origins, columns: layout.columns)
        }
    }

    private mutating func rewrap(origins: [RowOrigin], columns: Int) -> Bool {
        var result = [Span]()
        for span in spans {
            let origin = origins[span.row]
            guard span.columns.upperBound <= origin.length else { return false }
            let start = origin.column + span.columns.lowerBound
            var row = origin.row + start / columns
            guard row >= 0 else { return false }
            var column = start % columns
            var remaining = span.columns.count
            while remaining > 0 {
                let count = min(remaining, columns - column)
                let piece = Span(row: row, columns: column..<(column + count))
                Self.append(piece, to: &result)
                remaining -= count
                row += 1
                column = 0
            }
        }
        first = result[0]
        rest = Array(result.dropFirst())
        return true
    }

    /// Widening can reunite fragments of the original range.
    private static func append(_ piece: Span, to result: inout [Span]) {
        if let last = result.last, last.row == piece.row,
            last.columns.upperBound == piece.columns.lowerBound
        {
            result[result.count - 1].columns = last.columns.lowerBound..<piece.columns.upperBound
        } else {
            result.append(piece)
        }
    }
}
