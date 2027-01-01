// Copyright (c) 2027 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveSelectionLengthTests {
    private func wrapped(_ text: String, step: Int) throws -> LiveSession {
        var session = try terminal(20, 2, history: 256)
        let bytes = Array(text.utf8)
        for index in stride(from: 0, to: bytes.count, by: step) {
            #expect(session.receive(bytes[index...].prefix(step)).isEmpty)
        }
        return session
    }

    @Test(arguments: [1, 3, 64, 4096])
    func earlySelectionCountsVisibleUTF16AcrossALongSoftLine(step: Int) throws {
        let start = "0123456789A界e\u{301}\u{308}\u{1b}[8m👩‍💻\u{1b}[0m!"
        let text = "A界e\u{301}\u{308}  !"
        var session = try wrapped(start + String(repeating: "x", count: 2_000) + "界", step: step)
        let first = LivePosition(row: 0, offset: 10)
        let last = LivePosition(row: 0, offset: 10 + text.utf16.count)
        let original = try #require(session.document.selection(from: first, to: last))
        var ranges = [original]
        // At 12 columns 界 leaves a gap. At 8 and 16 the concealed glyph
        // fills the row with two spaces and the exclamation mark wraps.
        let steps = [(12, 0, 10, 1, 7), (8, 1, 2, 2, 1), (16, 0, 10, 1, 1), (20, 0, 10, 0, 18)]
        for (width, row, offset, endRow, endOffset) in steps {
            try #require(session.resize(try liveSize(width, 2), preserving: &ranges))
            let moved = try #require(ranges.first)
            #expect(moved.first == LivePosition(row: row, offset: offset))
            #expect(moved.last == LivePosition(row: endRow, offset: endOffset))
            let selected = try #require(session.document.text(for: moved))
            #expect(selected.utf8.elementsEqual(text.utf8))
        }
        #expect(ranges == [original])
    }

    @Test
    func anEndpointCanDivideTheTwoSpacesMaskingAWideGlyph() throws {
        let printed = "A\u{1b}[4G\u{1b}[8m👩‍💻\u{1b}[0mZ"
        var session = try terminal(8, 2, showing: printed)
        let first = LivePosition(row: 0, offset: 2)
        let middle = LivePosition(row: 0, offset: 4)
        let last = LivePosition(row: 0, offset: 6)
        let original = try [
            #require(session.document.selection(from: first, to: middle)),
            #require(session.document.selection(from: middle, to: last)),
        ]
        var ranges = original
        try #require(session.resize(try liveSize(4, 2), preserving: &ranges))
        // Two unwritten columns stay after A. The fourth column is wrap padding.
        let split = LivePosition(row: 1, offset: 1)
        #expect(ranges.first?.last == split)
        #expect(ranges.last?.first == split)
        #expect(ranges.compactMap { session.document.text(for: $0) } == ["  ", " Z"])
        // Now the whole mask fits at the right margin, leaving Z on its own row.
        try #require(session.resize(try liveSize(5, 2), preserving: &ranges))
        #expect(ranges.last?.first == middle)
        #expect(ranges.last?.last == LivePosition(row: 1, offset: 1))
        try #require(session.resize(try liveSize(8, 2), preserving: &ranges))
        #expect(ranges == original)
    }

    @Test(arguments: [1, 8192])
    func evictingOneWordKeepsOnlyTheSurvivingOccurrencesInCallerOrder(step: Int) throws {
        // Each word occupies four columns but seven visible UTF-16 units.
        // The endpoints are inside the mask and inside the emoji respectively.
        let word = "\u{1b}[8m界\u{1b}[0m👩‍💻"
        let parent = try wrapped(String(repeating: word, count: 259), step: step)
        let words = try [1, 8, 15].map { offset in
            let first = LivePosition(row: 0, offset: offset)
            let last = LivePosition(row: 0, offset: offset + 3)
            return try #require(parent.document.selection(from: first, to: last))
        }
        // One word per row leaves room for exactly 258 words.
        let narrow = try liveSize(4, 2)
        var kept = parent
        var ranges = [words[2], words[1]]
        try #require(kept.resize(narrow, preserving: &ranges))
        #expect(ranges.map(\.rows) == [1..<2, 0..<1])
        #expect(ranges.compactMap { kept.document.text(for: $0) } == [" 👩", " 👩"])
        try #require(kept.resize(parent.size, preserving: &ranges))
        #expect(ranges == [words[1], words[0]])

        var clipped = parent
        var partial = [words[1], words[0]]
        try #require(clipped.resize(narrow, preserving: &partial))
        #expect(partial.isEmpty)
    }

    @Test
    func hiddenInkOnlyChangesACrossRowSelectionWhenItBecomesVisible() throws {
        var session = try terminal(12, 2, showing: "\u{1b}[?1049hA\u{1b}[9GX\r\nB")
        try #require(session.resize(try liveSize(6, 2)))
        let first = LivePosition(row: 0, offset: 0)
        let last = LivePosition(row: 1, offset: 1)
        let original = try #require(session.document.selection(from: first, to: last))
        var ranges = [original]
        try #require(session.resize(try liveSize(4, 2), preserving: &ranges))
        #expect(ranges == [original])
        #expect(session.document.text(for: original) == "A\nB")
        try #require(session.resize(try liveSize(9, 2), preserving: &ranges))
        #expect(ranges.isEmpty)
        #expect(session.document.text(for: original) == "A       X\nB")
    }
}
