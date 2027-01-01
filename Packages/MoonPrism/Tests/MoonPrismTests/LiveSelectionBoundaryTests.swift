// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveSelectionBoundaryTests {
    // Construct the oracle from the input's Unicode scalars. Every legal
    // pair includes boundaries within combining sequences and emoji clusters.
    @Test
    func everyScalarSpanSurvivesRepeatedReflowAndHistoryTransfers() throws {
        let text = "a界e\u{301}🌙👩‍💻👋🏿  z"
        let scalars = text.unicodeScalars.map { String($0) }
        let offsets = scalars.reduce(into: [0]) { $0.append(($0.last ?? 0) + $1.utf16.count) }
        var session = try terminal(40, 2, history: 24, showing: text)
        var original = [LiveSelection]()
        var bytes = [[UInt8]]()
        for start in scalars.indices {
            for end in (start + 1)...scalars.count {
                let first = LivePosition(row: 0, offset: offsets[start])
                let last = LivePosition(row: 0, offset: offsets[end])
                original.append(try #require(session.document.selection(from: first, to: last)))
                bytes.append(Array(scalars[start..<end].joined().utf8))
            }
        }
        var ranges = original
        for (width, height) in [(2, 1), (7, 4), (3, 2), (3, 1), (5, 6), (40, 2)] {
            let saved = session
            let prior = ranges
            #expect(session.resize(try liveSize(width, height), preserving: &ranges) == true)
            let actual = ranges.compactMap { session.document.text(for: $0).map { Array($0.utf8) } }
            #expect(actual == bytes)
            try checkSingleSelections(prior, in: saved, resizingTo: session.size, expected: ranges)
        }
        #expect(ranges == original)
    }

    private func checkSingleSelections(
        _ spans: [LiveSelection], in session: LiveSession, resizingTo size: LiveSize,
        expected: [LiveSelection]
    ) throws {
        try #require(spans.count == expected.count)
        for (span, moved) in zip(spans, expected) {
            var branch = session
            var single = [span]
            try #require(branch.resize(size, preserving: &single))
            #expect(single == [moved])
        }
    }

    @Test
    func unusedRowsFollowTheLastPrintedRowOnlyWhileThereIsRoom() throws {
        var session = try terminal(8, 4, showing: "abcdef")
        let first = LivePosition(row: 0, offset: 5)
        let end = LivePosition(row: 2, offset: 0)
        var ranges = [try #require(session.document.selection(from: first, to: end))]
        #expect(session.resize(try liveSize(3, 4), preserving: &ranges) == true)
        let selected = try #require(ranges.first)
        #expect(selected.last == LivePosition(row: 3, offset: 0))
        #expect(session.document.text(for: selected) == "f\n\n")
        #expect(session.document.viewportTextRows.map(\.text) == ["abc", "def", "", ""])
        #expect(session.resize(try liveSize(2, 3), preserving: &ranges) == true)
        #expect(ranges.isEmpty)
        #expect(session.resize(try liveSize(3, 4), preserving: &ranges) == true)
        #expect(ranges.isEmpty)
    }

    @Test
    func aLayoutSeparatorCannotBecomeAnAdjacentGlyph() throws {
        var session = try terminal(3, 3, showing: "abcdef")
        let before = LivePosition(row: 0, offset: 3)
        let after = LivePosition(row: 1, offset: 0)
        let span = try #require(session.document.selection(from: before, to: after))
        #expect(session.document.text(for: span) == "")
        var ranges = [span]
        #expect(session.resize(try liveSize(6, 2), preserving: &ranges) == true)
        #expect(ranges.isEmpty)
    }
}
