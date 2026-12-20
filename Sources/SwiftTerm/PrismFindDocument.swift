// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// One ordered observation. NSTextView includes a layout separator at every
/// row; Find follows logical text. All offsets below are in UTF-16.
struct PrismFindDocument {
    typealias Row = (text: String, unused: Int, joined: Bool, startsWide: Bool)
    private let first: Int
    private let height: Int
    private let text: String
    private let offsets: [(logical: Int, physical: Int)]

    init(rows: [Row], first: Int, height: Int) {
        self.first = first
        self.height = height
        var value = ""
        var removed = 0
        var physical = 0
        var starts = [(Int, Int)]()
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
            starts.append((physical - removed, physical))
            value += row.text
            physical += row.text.utf16.count + 1
        }
        text = value
        offsets = starts
    }

    struct Hit: Equatable {
        let scroll: Int
        let selection: NSRange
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
        guard let match = occurrence(expression, forward: forward, after: after) else { return nil }
        return hit(match)
    }

    // Enumerate from the start in either direction. For "AA" in "AAAAA"
    // Previous must visit 2 then 0, not 3 then 1.
    private func occurrence(
        _ expression: NSRegularExpression, forward: Bool, after: NSRange?
    ) -> NSRange? {
        var result: NSRange?
        var wrapped: NSRange?
        let all = NSRange(location: 0, length: text.utf16.count)
        expression.enumerateMatches(in: text, range: all) { match, _, stop in
            guard let range = match?.range, range.length > 0 else { return }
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

    private func hit(_ match: NSRange) -> Hit? {
        let range = (text as NSString).rangeOfComposedCharacterSequences(for: match)
        let end = NSMaxRange(range)
        guard let startRow = offsets.lastIndex(where: { $0.logical <= range.location }),
            let endRow = offsets.lastIndex(where: { $0.logical < end }),
            endRow - startRow < height
        else { return nil }
        let top = max(endRow - height + 1, min(first, startRow))
        let start = range.location + offsets[startRow].physical - offsets[startRow].logical
        let finish = end + offsets[endRow].physical - offsets[endRow].logical
        let selection = NSRange(location: start - offsets[top].physical, length: finish - start)
        return Hit(scroll: first - top, selection: selection, occurrence: match)
    }
}
