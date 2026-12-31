// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// One ordered observation. NSTextView includes a layout separator at every
/// row; Find follows logical text. All offsets below are in UTF-16.
struct PrismFindDocument {
    typealias Row = (text: String, unused: Int, joined: Bool, startsWide: Bool)
    private let first: Int
    private let height: Int
    private let rows: [Row]
    let alternate: Bool
    private let text: String
    private let offsets: [(logical: Int, physical: Int, end: Int)]

    init(rows: [Row], first: Int, height: Int, alternate: Bool = false) {
        self.rows = rows
        self.alternate = alternate
        self.first = first
        self.height = height
        var value = ""
        var removed = 0
        var physical = 0
        var starts = [(Int, Int, Int)]()
        for (index, row) in rows.enumerated() {
            if index > 0 {
                if !row.joined {
                    value += "\n"
                } else if rows[index - 1].unused > 0 && !row.startsWide {
                    // A remaining margin gap is searchable. The layout
                    // separator locates that gap but yields no text on Copy.
                    value += " "
                } else {
                    removed += 1
                }
            }
            let length = row.text.utf16.count
            starts.append((physical - removed, physical, physical - removed + length))
            value += row.text
            physical += length + 1
        }
        text = value
        offsets = starts
    }

    func viewport(scroll: Int = 0) -> ArraySlice<Row> {
        let start = first - scroll
        return rows[start..<(start + height)]
    }

    struct Hit: Equatable {
        let scroll: Int
        let selection: NSRange
        // Relative to the selected viewport. Older rows may be evicted
        // while the same occurrence remains visible and selected.
        let occurrence: NSRange
    }

    func find(
        _ query: String, settings: TerminalFindOptions, forward: Bool, after: NSRange?
    ) throws -> Hit? {
        guard !query.isEmpty else { return nil }
        var pattern = settings.regex ? query : NSRegularExpression.escapedPattern(for: query)
        if settings.wholeWord { pattern = "\\b(?:" + pattern + ")\\b" }
        var options: NSRegularExpression.Options = [.anchorsMatchLines]
        if !settings.caseSensitive { options.insert(.caseInsensitive) }
        let expression = try NSRegularExpression(pattern: pattern, options: options)
        let previous = after.map {
            NSRange(location: offsets[first].logical + $0.location, length: $0.length)
        }
        guard
            let match = occurrence(
                expression, forward: forward, after: previous, regex: settings.regex)
        else {
            return nil
        }
        return hit(match)
    }

    // Enumerate from the start in either direction. For "AA" in "AAAAA"
    // Previous must visit 2 then 0, not 3 then 1.
    private func occurrence(
        _ expression: NSRegularExpression, forward: Bool, after: NSRange?, regex: Bool
    ) -> NSRange? {
        var result: NSRange?
        var wrapped: NSRange?
        var cursor = MatchCursor(regex: regex)
        let all = NSRange(location: 0, length: text.utf16.count)
        expression.enumerateMatches(in: text, options: .reportProgress, range: all) {
            match, _, stop in
            guard let range = visibleMatch(match, cursor: &cursor, stop: stop) else { return }
            if forward {
                if wrapped == nil { wrapped = range }
                if range.location >= after.map(NSMaxRange) ?? 0 {
                    result = range
                    stop.pointee = true
                }
            } else {
                wrapped = range
                if range.location < after?.location ?? Int.max { result = range }
            }
        }
        return result ?? wrapped
    }

    private struct MatchCursor {
        let regex: Bool
        var row = 0
        private var progress = 0

        init(regex: Bool) { self.regex = regex }

        // Even a literal miss can be slow on repetitive text. Amortize the
        // task lookup over progress reports, never actual matches or regexes.
        mutating func shouldCheckCancellation(_ match: NSTextCheckingResult?) -> Bool {
            if match != nil || regex { return true }
            progress += 1
            return progress.isMultiple(of: 128)
        }
    }

    private func visibleMatch(
        _ match: NSTextCheckingResult?, cursor: inout MatchCursor,
        stop: UnsafeMutablePointer<ObjCBool>
    ) -> NSRange? {
        if cursor.shouldCheckCancellation(match) && Task.isCancelled {
            stop.pointee = true
            return nil
        }
        guard let range = match?.range, range.length > 0, fits(range, row: &cursor.row) else {
            return nil
        }
        return range
    }

    // A long wrapped match can exceed the viewport even when a later
    // occurrence fits. Matches arrive in order, so visit each row at most once.
    private func fits(_ range: NSRange, row: inout Int) -> Bool {
        while row + 1 < offsets.count, offsets[row + 1].logical <= range.location {
            row += 1
        }
        let last = min(offsets.count, row + height) - 1
        return NSMaxRange(range) <= offsets[last].end
    }

    private func hit(_ match: NSRange) -> Hit? {
        let range = (text as NSString).rangeOfComposedCharacterSequences(for: match)
        let end = NSMaxRange(range)
        guard let startRow = offsets.lastIndex(where: { $0.logical <= range.location }),
            let endRow = offsets.lastIndex(where: { $0.logical < end })
        else { return nil }
        let start = range.location + offsets[startRow].physical - offsets[startRow].logical
        let finish = end + offsets[endRow].physical - offsets[endRow].logical
        // Selecting the separator itself requires the next row in the view.
        let last = offsets.lastIndex { $0.physical <= finish } ?? endRow
        guard last - startRow < height else { return nil }
        let top = max(last - height + 1, min(first, startRow))
        let selection = NSRange(location: start - offsets[top].physical, length: finish - start)
        let relative = NSRange(
            location: match.location - offsets[top].logical, length: match.length)
        return Hit(scroll: first - top, selection: selection, occurrence: relative)
    }
}

extension PrismFindDocument {
    init(viewportOf page: PrismMachine) {
        self.init(
            rows: page.document.viewportTextRows, first: 0, height: page.rows,
            alternate: page.alternate)
    }

    // A resize can insert or remove TextKit separators before the selection.
    // Search and display offsets can therefore move by different amounts.
    func ranges(of selection: PrismHistorySelection, in viewport: Range<Int>)
        -> (physical: NSRange, logical: NSRange)?
    {
        guard viewport.contains(selection.first.row), viewport.contains(selection.last.row)
        else { return nil }
        let start = offsets[selection.first.row - viewport.lowerBound]
        let end = offsets[selection.last.row - viewport.lowerBound]
        let lower = selection.first.offset
        let upper = selection.last.offset
        return (
            NSRange((start.physical + lower)..<(end.physical + upper)),
            NSRange((start.logical + lower)..<(end.logical + upper))
        )
    }
}
