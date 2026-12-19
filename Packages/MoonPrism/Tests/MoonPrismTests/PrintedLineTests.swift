// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

// Independent layout oracle. Lay out complete logical lines on an unlimited
// page, then crop it once. No cursor, wrap flag or incremental scroll model.
private struct Fragment {
    let start: Int
    let length: Int

    static func page(_ lines: [Int], width: Int) -> [Fragment] {
        var page = [Fragment]()
        for length in lines {
            let first = page.count
            for offset in stride(from: 0, to: length, by: width) {
                page.append(Fragment(start: first, length: min(width, length - offset)))
            }
        }
        return page
    }

    func ending(after count: Int, next: Fragment?) -> LineEnding {
        if count < length { return .printed(32) }
        guard count == length, let next else { return .unknown }
        return next.start == start ? .screenWrap : .lineFeed
    }
}

@Test(arguments: [1, 2, 4], [1, 2, 3])
func printedLinesAgreeWithACroppedPage(width: Int, height: Int) throws {
    let blank = Array(repeating: UInt8(32), count: width)
    let screen = try Screen(rows: Array(repeating: blank, count: height))
    let start = try screen.stream(wrap: .delayed)
    let lengths = Set([1, width, width + 1, 2 * width + 1]).sorted()
    for first in lengths {
        for middle in lengths {
            for last in lengths {
                let lines = [first, middle, last]
                let text = lines.map { String(repeating: " ", count: $0) }.joined(separator: "\r\n")
                let state = try screen.feed(Array(text.utf8), from: start).state
                #expect(state.board.rows == start.board.rows)
                try checkPage(lines, state: state)
            }
        }
    }
}

private func checkPage(_ lines: [Int], state: StreamState) throws {
    let width = state.board.columnCount
    let page = Fragment.page(lines, width: width)
    let visible = page.suffix(state.board.rowCount)
    for (row, fragment) in visible.enumerated() {
        let index = fragment.start - visible.startIndex
        let next = visible.dropFirst(row + 1).first
        let expected: LineStart = index < 0 ? .clipped : .visible(row: index)
        for length in 1...width {
            let observed = try state.lineStart(row: row, prefixLength: length)
            #expect(observed == (length > fragment.length ? .unknown : expected))
            let ending = try state.lineEnding(row: row, prefixLength: length)
            #expect(ending == fragment.ending(after: length, next: next))
        }
    }
}
