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

/// A position in a specific board. A watch retains no board or history.
public struct Watch: Sendable, Equatable {
    public let at: Cut
    public let row: Int
    public let columns: Range<Int>

    fileprivate init(at: Cut, row: Int, columns: Range<Int>) {
        self.at = at
        self.row = row
        self.columns = columns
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

        var span = Span(row: row, columns: columns)
        for edit in path {
            guard span.advance(through: edit.operation) else { return .lost(by: edit) }
        }
        return .live(Watch(at: target, row: span.row, columns: span.columns))
    }
}

private struct Span {
    var row: Int
    var columns: Range<Int>

    /// Move the span if its original cells survive the operation.
    mutating func advance(through operation: ScreenOperation) -> Bool {
        switch operation {
        case .put(let r, let c, _):
            return r != row || !columns.contains(c)
        case .erase(let r):
            return r != row
        case .deleteCharacter(let r, let c):
            return r != row || deleteCharacter(at: c)
        case .deleteTopRow:
            guard row > 0 else { return false }
            row -= 1
            return true
        }
    }

    private mutating func deleteCharacter(at column: Int) -> Bool {
        if column < columns.lowerBound {
            columns = (columns.lowerBound - 1)..<(columns.upperBound - 1)
            return true
        }
        return !columns.contains(column)
    }
}
