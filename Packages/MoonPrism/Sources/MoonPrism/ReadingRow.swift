// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// One observed column. A wide glyph occupies the next column only when that
/// column is blank. A concealed glyph carries its width without its spelling.
public enum ReadingCell: Sendable {
    /// An unwritten column, including a wide glyph's continuation.
    case blank
    /// Preserve the exact spelling, including a literal space. Empty text
    /// counts as an unwritten column.
    case text(String, wide: Bool = false)
    case concealed(wide: Bool = false)

    fileprivate var isBlank: Bool {
        switch self {
        case .blank: true
        case .text(let value, _): value.isEmpty
        case .concealed: false
        }
    }

    fileprivate var isWide: Bool {
        switch self {
        case .blank: false
        case .text(let value, let wide): wide && !value.isEmpty
        case .concealed(let wide): wide
        }
    }

    fileprivate func spelling(spansTwo: Bool) -> String {
        switch self {
        case .blank: " "
        case .text(let value, _): value.isEmpty ? " " : value
        case .concealed: spansTwo ? "  " : " "
        }
    }
}

/// A physical row of cells in left-to-right order.
public struct ReadingRow: Sendable {
    let cells: [ReadingCell]
    let continuesPrevious: Bool

    /// Use `continuesPrevious` when this row starts with a soft wrap.
    public init(cells: [ReadingCell], continuesPrevious: Bool = false) {
        self.cells = cells
        self.continuesPrevious = continuesPrevious
    }

    fileprivate func append(through last: Int, to text: inout String, limit: Int) -> Bool {
        var column = 0
        while column <= last {
            let cell = cells[column]
            column += 1
            // Even the last written glyph can occupy a trailing blank.
            let spansTwo = cell.isWide && column < cells.count && cells[column].isBlank
            if spansTwo { column += 1 }
            let value = cell.spelling(spansTwo: spansTwo)
            guard value.utf8.count <= limit - text.utf8.count else { return false }
            text += value
        }
        return true
    }
}

extension Reading {
    /// Keep written content within a UTF-8 budget. Unwritten suffixes and
    /// trailing empty rows contribute no bytes. Interior gaps become spaces.
    public static func capture(rows: some Sequence<ReadingRow>, byteLimit: Int) -> ReadingCapture {
        var text = ""
        var pendingBreaks = 0
        for (index, row) in rows.enumerated() {
            if index > 0, !row.continuesPrevious { pendingBreaks += 1 }
            guard let last = row.cells.lastIndex(where: { !$0.isBlank }) else { continue }
            guard pendingBreaks <= byteLimit - text.utf8.count else { return .exceedsLimit }
            text += String(repeating: "\n", count: pendingBreaks)
            pendingBreaks = 0
            guard row.append(through: last, to: &text, limit: byteLimit) else {
                return .exceedsLimit
            }
        }
        return capture(text, byteLimit: byteLimit)
    }
}
