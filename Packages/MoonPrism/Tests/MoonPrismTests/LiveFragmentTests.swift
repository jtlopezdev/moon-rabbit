// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

@testable import MoonPrism

struct LiveFragmentTests {
    @Test
    func editsOnTheSecondFragmentLeaveTheFirstAndTheSnapshotIntact() throws {
        var session = try terminal(8, 2, showing: "abcd界ef")
        let original = session
        #expect(session.resize(try liveSize(4, 2)) == true)
        let narrow = session
        #expect(narrow.visible == ["abcd", "界ef"])
        for (edit, expected) in [
            ("\u{1b}[X", "  ef"), ("\u{1b}[P", " ef"), ("Z", "Z ef"), ("é", "é ef"),
        ] {
            var copy = narrow
            copy.expectOutput("\u{1b}[2;1H" + edit)
            #expect(copy.textRows().map(\.text) == ["abcd", expected])
            #expect(copy.resize(original.size) == true)
            #expect(copy.export() == "abcd" + expected + "\n\n")
            #expect(narrow.visible == ["abcd", "界ef"])
            #expect(original.visible == ["abcd界ef", ""])
        }
    }

    @Test
    func deepSelectionsCrossRepeatedWrapsAndStoragePagesInCallerOrder() throws {
        let record = "a界be\u{301}😀z"
        let log = Array(repeating: record, count: 260).joined(separator: "\r\n")
        var session = try terminal(8, 4, history: 800, showing: log)
        session.scroll(by: .max)
        let rows = [129, 1, 258, 127, 128]
        let original = try rows.map { row in
            let start = LivePosition(row: row, offset: 1)
            return try #require(
                session.document.selection(from: start, to: .init(row: row, offset: 7)))
        }
        var ranges = original
        for (width, pieces, offset) in [(4, 2, 4), (3, 3, 2), (8, 1, 7), (3, 3, 2), (8, 1, 7)] {
            #expect(session.resize(try liveSize(width, 4), preserving: &ranges) == true)
            let document = session.document
            #expect(document.rows.count == pieces * 260 && document.viewport == 0..<4)
            #expect(ranges.count == rows.count)
            for (row, range) in zip(rows, ranges) {
                #expect(range.first == LivePosition(row: pieces * row, offset: 1))
                #expect(range.last == LivePosition(row: pieces * (row + 1) - 1, offset: offset))
                let text = try #require(document.text(for: range))
                #expect(text.utf8.elementsEqual("界be\u{301}😀".utf8))
            }
        }
        #expect(ranges == original)
    }

    @Test
    func aRotatedHistoryRingKeepsItsLimitAfterResizingAndRefilling() throws {
        let records = (0..<275).map { String($0) }
        let text = records.prefix(270).joined(separator: "\r\n")
        var session = try terminal(6, 2, history: 130, showing: text)
        session.scroll(by: .max)
        let snapshot = session
        #expect(session.resize(try liveSize(4, 4)) == true)
        #expect(session.historyCount == 128)
        #expect(session.visible == Array(records[138..<142]))
        session.expectOutput("\r\n" + records.suffix(5).joined(separator: "\r\n"))
        #expect(session.historyCount == 130)
        #expect(session.textRows().map(\.text) == Array(records[141...]))
        #expect(session.visible == Array(records[141..<145]))
        #expect(snapshot.textRows().map(\.text) == Array(records[138..<270]))
    }

    @Test
    func ordinaryCutsShareCellsButTinySurvivingSuffixesReleaseTheWideBuffer() throws {
        let parent = try terminal(12, 1, history: 0, showing: "abcdefghijkl")
        let source = parent.document.page.physicalRow(at: 0)
        for width in [3, 2] {
            var copy = parent
            #expect(copy.resize(try liveSize(width, 1)) == true)
            let row = copy.document.page.physicalRow(at: 0)
            var suffix = source.portion((12 - width)..<12)
            suffix.origin = .wrapped
            #expect(row.sharesLayout(with: suffix) == (width == 3))
            #expect(copy.visible == [width == 3 ? "jkl" : "kl"])
        }
        #expect(parent.visible == ["abcdefghijkl"])
    }
}
