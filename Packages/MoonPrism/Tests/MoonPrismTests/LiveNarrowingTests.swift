// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

@testable import MoonPrism

struct LiveNarrowingTests {
    @Test
    func losingOneDuplicateCannotRetargetTheSelectionToItsTwin() throws {
        var session = try terminal(4, 1, history: 4, showing: "abcdabcd\r\nabcdabcd\r\nX")
        try #require(session.resize(try liveSize(8, 1)))
        let spans = try [0, 1].map { row in
            let start = LivePosition(row: row, offset: 3)
            return try #require(
                session.document.selection(from: start, to: .init(row: row, offset: 6)))
        }
        let size = try liveSize(2, 1)
        for selection in [[spans[0]], [spans[1]], spans] {
            var copy = session
            var ranges = selection
            try #require(copy.resize(size, preserving: &ranges))
            if selection == [spans[1]] {
                let kept = try #require(ranges.first)
                #expect(kept.first == LivePosition(row: 1, offset: 1))
                #expect(kept.last == LivePosition(row: 2, offset: 2))
                #expect(copy.document.text(for: kept) == "dab")
            } else {
                #expect(ranges.isEmpty)
            }
            #expect(copy.export() == "abcdabcd\nX\n")
            #expect(session.export() == "abcdabcd\nabcdabcd\nX\n")
        }
    }

    @Test
    func theOnlyWideGlyphCanArriveInTheSecondBuffer() throws {
        let log = "abcd\u{1b}[31m界ef\u{1b}[m\r\nX"
        var session = try terminal(4, 1, history: 12, showing: log)
        let first = LivePosition(row: 0, offset: 3)
        var ranges = [
            try #require(session.document.selection(from: first, to: .init(row: 1, offset: 2)))
        ]
        for width in [8, 5, 8, 3, 8, 5] {
            try #require(session.resize(try liveSize(width, 1), preserving: &ranges))
            let span = try #require(ranges.first)
            #expect(session.document.text(for: span) == "d界e")
            if width == 5 {
                let rows = try #require(session.document.content(in: 0..<2))
                #expect(rows.joins == [false, true])
                #expect(rows.lines.map { $0.map(\.width) } == [[1, 1, 1, 1], [2, 0, 1, 1]])
                #expect(rows.lines[1].first?.style.foreground == .indexed(1))
            }
        }
    }

    @Test
    func untrackedHistoryMatchesTheProjectingLayoutThroughEditsAndCuts() throws {
        let prefix = String(repeating: "x", count: 79)
        let record = prefix + "界" + String(repeating: "y", count: 38) + "😀e\u{301}"
        let hidden = "\u{1b}[8mabc界d\u{1b}[0m"
        let records = [record, hidden, "", "abcdef", "界界", "ab界cd", "1234567890"]
        var session = try terminal(80, 1, history: 260, showing: records.joined(separator: "\r\n"))
        session.expectOutput("\u{1b}[1;4H界\u{1b}[1;1HA\r\nX")
        for width in [120, 53, 86, 80, 4, 2, 7, 120] {
            let history = session.document.page.retained
            var general = LivePageLayout(
                columns: width, rows: 1, history: LivePageHistory(limit: 260))
            for row in history { general.append(row, startsPrompt: false) { _ in } }
            general.finish()
            try #require(session.resize(try liveSize(width, 1)))
            let actual = session.document.page.retained
            #expect(actual.count == general.total)
            for (row, expected) in zip(actual, general.output) {
                #expect(row.origin == expected.origin)
                #expect(row.visible(width) == expected.visible(width))
                #expect(
                    row.textRow(width).text.utf8.elementsEqual(expected.textRow(width).text.utf8))
            }
        }
    }

    @Test(arguments: [0, 1, 2, 127, 128, 129, 130, 257])
    func pairedWritesRespectEveryBoundaryAndVacatedSlot(limit: Int) {
        var history = RetainedRows<Int>(limit: limit)
        var expected = [Int]()
        for number in stride(from: 0, through: 538, by: 2) {
            history.append(number, number + 1)
            expected = Array((expected + [number, number + 1]).suffix(limit))
            if number == 130 || number == 398 {
                let remove = min(3, expected.count)
                let taken = history.takeNewest(remove, replacingWith: -1)
                #expect(taken == Array(expected.suffix(remove)))
                expected.removeLast(remove)
            }
            if Array(history) != expected {
                Issue.record("Wrong history after appending \(number) and its successor")
                return
            }
        }
    }

    @Test
    func restoringAcrossTheRingBoundaryLeavesSnapshotsAndSuffixesInOrder() {
        var history = RetainedRows<Int>(limit: 131)
        for row in 0..<137 { history.append(row) }
        let saved = history
        #expect(history.takeNewest(0, replacingWith: -1).isEmpty)
        #expect(history.takeNewest(11, replacingWith: -1) == Array(126..<137))
        #expect(Array(history) == Array(6..<126))
        for row in 200..<211 { history.append(row) }
        #expect(Array(history.withLimit(14)) == Array(123..<126) + Array(200..<211))
        #expect(Array(history.withLimit(150)) == Array(6..<126) + Array(200..<211))
        #expect(history.withLimit(0).isEmpty)
        #expect(Array(saved) == Array(6..<137))
        #expect(history.takeNewest(131, replacingWith: -1) == Array(6..<126) + Array(200..<211))
        #expect(history.isEmpty)
    }

    @Test
    func traversalSkipsVacatedSlotsAndUnusedSpaceBeyondTheRingLimit() {
        var history = RetainedRows<Int>(limit: 135)
        for row in 0..<135 { history.append(row) }
        #expect(history.takeNewest(4, replacingWith: -1) == Array(131..<135))
        history = history.withLimit(131)
        for row in 131..<140 { history.append(row) }
        #expect(history.takeNewest(3, replacingWith: -1) == [137, 138, 139])
        var positions = [Int]()
        var rows = [Int]()
        history.forEachRow { position, row in
            positions.append(position)
            rows.append(row)
        }
        #expect(positions == Array(0..<128))
        #expect(rows == Array(9..<137))
    }

    @Test
    func fittingHistoryUsesTheWholeRowWidthAcrossBothKindsOfWrap() throws {
        var printed = try terminal(8, 1, history: 6, showing: "abcdefgh\r\nX")
        try #require(printed.resize(try liveSize(4, 1)))
        let prefix = printed.document.page.physicalRow(at: 0)
        let continuation = printed.document.page.physicalRow(at: 1)
        #expect(prefix.fitsWithoutReflow(4))
        #expect(!prefix.fitsWithoutReflow(3))
        #expect(!continuation.fitsWithoutReflow(8))

        var wrapped = try terminal(4, 1, history: 6, showing: "abcdefgh\r\nX")
        try #require(wrapped.resize(try liveSize(8, 1)))
        let combined = wrapped.document.page.physicalRow(at: 0)
        #expect(!combined.fitsWithoutReflow(4))
        #expect(combined.fitsWithoutReflow(8))
        try #require(wrapped.resize(try liveSize(4, 1)))
        #expect(wrapped.textRows().map(\.text) == ["abcd", "efgh", "X"])
    }
}
