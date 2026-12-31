// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveSelectionReflowTests {
    private func span(
        _ document: LiveDocument, row: Int, offsets: Range<Int>,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> LiveSelection {
        let first = LivePosition(row: row, offset: offsets.lowerBound)
        let last = LivePosition(row: row, offset: offsets.upperBound)
        return try #require(
            document.selection(from: first, to: last), sourceLocation: sourceLocation)
    }

    @Test
    func narrowingPreservesHardBreaksAndRemovesOnlySoftWraps() throws {
        var session = try terminal(6, 4, history: 8, showing: "abcdefghij\r\nKLMN")
        let old = session.document
        let first = LivePosition(row: 0, offset: 1)
        let last = LivePosition(row: 2, offset: 3)
        let selection = try #require(old.selection(from: last, to: first))
        #expect(old.text(for: selection) == "bcdefghij\nKLM")
        var selections = [selection]
        #expect(session.resize(try liveSize(4, 4), preserving: &selections) == true)
        let next = session.document
        #expect(next.text(in: 0..<4)?.text == "abcd\nefgh\nij\nKLMN")
        let moved = try #require(selections.first)
        #expect(moved == next.selection(from: first, to: .init(row: 3, offset: 3)))
        #expect(next.text(for: moved) == "bcdefghij\nKLM")
        #expect(session.resize(try liveSize(6, 4), preserving: &selections) == true)
        #expect(selections == [selection])
    }

    @Test
    func wideGapsAndUTF16OffsetsSurviveEveryTransportCut() throws {
        let bytes = Array("éa界e\u{301}😀z".utf8)
        for cut in 0...bytes.count {
            var session = try terminal(10, 3)
            _ = session.receive(bytes.prefix(cut))
            _ = session.receive(bytes.dropFirst(cut))
            let original = try span(session.document, row: 0, offsets: 0..<7)
            var selections = [original]
            #expect(session.resize(try liveSize(3, 3), preserving: &selections) == true)
            let next = session.document
            #expect(next.text(in: 0..<3)?.text == "éa\n界e\u{301}\n😀z")
            let moved = try #require(selections.first)
            #expect(moved.first == LivePosition(row: 0, offset: 0))
            #expect(moved.last == LivePosition(row: 2, offset: 2))
            let text = try #require(next.text(for: moved))
            #expect(text.utf8.elementsEqual("éa界e\u{301}😀".utf8))
            #expect(session.resize(try liveSize(10, 3), preserving: &selections) == true)
            #expect(selections == [original])
        }
    }

    @Test
    func repeatedWordsKeepTheirOrderAndBothSidesOfEachWrap() throws {
        var session = try terminal(12, 3, showing: "samesamesame")
        let old = session.document
        let original = try [
            span(old, row: 0, offsets: 8..<12),
            span(old, row: 0, offsets: 0..<4),
            span(old, row: 0, offsets: 4..<8),
        ]
        var selections = original
        #expect(session.resize(try liveSize(4, 3), preserving: &selections) == true)
        let expected = try [2, 0, 1].map { try span(session.document, row: $0, offsets: 0..<4) }
        #expect(selections == expected)
        #expect(session.resize(try liveSize(12, 3), preserving: &selections) == true)
        #expect(selections == original)
    }

    @Test
    func printedSpacesAndBlankLinesAreSelectableAfterNarrowing() throws {
        var session = try terminal(6, 4, showing: "ab  \r\n\r\nZ ")
        let old = session.document
        let first = LivePosition(row: 0, offset: 1)
        let last = LivePosition(row: 2, offset: 2)
        let start = LivePosition(row: 0, offset: 4)
        let end = LivePosition(row: 2, offset: 0)
        var selections = [
            try #require(old.selection(from: first, to: last)),
            try #require(old.selection(from: start, to: end)),
        ]
        #expect(session.resize(try liveSize(3, 4), preserving: &selections) == true)
        let next = session.document
        #expect(next.text(in: 0..<4)?.text == "ab \n \n\nZ ")
        #expect(selections.compactMap { next.text(for: $0) } == ["b  \n\nZ ", "\n\n"])
        #expect(selections.last?.first == LivePosition(row: 1, offset: 1))
        #expect(selections.last?.last == LivePosition(row: 3, offset: 0))
    }
}

extension LiveSelectionReflowTests {
    @Test
    func aScrolledReaderKeepsTheSameOccurrenceAfterHistoryEviction() throws {
        var session = try terminal(8, 2, history: 2, showing: "sameAAAA\r\nsameAAAA\r\nsameAAAA")
        session.scroll(by: .max)
        let old = session.document
        #expect(old.viewport == 0..<2)
        let middle = try span(old, row: 1, offsets: 1..<7)
        var selections = [middle]
        #expect(session.resize(try liveSize(4, 2), preserving: &selections) == true)
        let next = session.document
        #expect(next.text(in: next.rows)?.text == "same\nAAAA\nsame\nAAAA")
        let moved = try #require(selections.first)
        #expect(moved.first == LivePosition(row: 0, offset: 1))
        #expect(moved.last == LivePosition(row: 1, offset: 3))
        #expect(next.text(for: moved) == "ameAAA")
        #expect(old.text(for: middle) == "ameAAA")
    }

    @Test
    func onlyTheSurvivingSuffixOfAWrappedLineCanCarrySelections() throws {
        let parent = try terminal(12, 2, history: 0, showing: "abcdabcdabcd")
        let old = parent.document
        let kept = try span(old, row: 0, offsets: 4..<8)
        let lost = try span(old, row: 0, offsets: 0..<4)
        let clipped = try span(old, row: 0, offsets: 3..<7)
        let size = try liveSize(4, 2)
        var branch = parent
        var selections = [kept]
        #expect(branch.resize(size, preserving: &selections) == true)
        let expected = try span(branch.document, row: 0, offsets: 0..<4)
        #expect(selections == [expected])
        for spans in [[lost], [clipped], [kept, lost], [clipped, kept]] {
            var next = parent
            var selected = spans
            #expect(next.resize(size, preserving: &selected) == true)
            #expect(next.document.text(in: 0..<2)?.text == "abcd\nabcd")
            #expect(selected.isEmpty)
        }
    }

    @Test
    func changingOnlyHeightTracksRowsAcrossTheHistoryBoundary() throws {
        let parent = try terminal(6, 3, history: 1, showing: "same\r\nsame\r\nsame\r\nsame")
        let old = parent.document
        let first = LivePosition(row: 1, offset: 2)
        let last = LivePosition(row: 2, offset: 1)
        var selections = [try #require(old.selection(from: first, to: last))]
        var branch = parent
        let small = try liveSize(6, 2)
        #expect(branch.resize(small, preserving: &selections) == true)
        let moved = try #require(selections.first)
        #expect(moved.first == LivePosition(row: 0, offset: 2))
        #expect(moved.last == LivePosition(row: 1, offset: 1))
        #expect(branch.document.text(for: moved) == "me\ns")
        #expect(branch.resize(try liveSize(6, 4), preserving: &selections) == true)
        #expect(branch.historyCount == 0)
        #expect(selections == [moved])
        var sibling = parent
        var evicted = [try span(old, row: 0, offsets: 0..<4)]
        #expect(sibling.resize(small, preserving: &evicted) == true)
        #expect(evicted.isEmpty)
    }

    @Test
    func alternatePageKeepsVisiblePrefixesAndRejectsHiddenTextBetweenEndpoints() throws {
        let parent = try terminal(6, 2, showing: "\u{1b}[?1049hab界cd\r\nZ")
        let old = parent.document
        let size = try liveSize(3, 2)
        let prefix = try span(old, row: 0, offsets: 0..<2)
        var selected = [prefix]
        var branch = parent
        #expect(branch.resize(size, preserving: &selected) == true)
        #expect(branch.document.text(in: 0..<2)?.text == "ab\nZ")
        #expect(selected == [prefix])
        let wide = try span(old, row: 0, offsets: 2..<3)
        let start = LivePosition(row: 0, offset: 1)
        let end = LivePosition(row: 1, offset: 1)
        let crossing = try #require(old.selection(from: start, to: end))
        for selection in [wide, crossing] {
            var sibling = parent
            var clipped = [selection]
            #expect(sibling.resize(size, preserving: &clipped) == true)
            #expect(clipped.isEmpty)
        }
    }

    @Test
    func rejectedResizesKeepTheOriginalSelection() throws {
        var session = try terminal(6, 2, showing: "abcdef")
        let original = try span(session.document, row: 0, offsets: 1..<4)
        var selections = [original]
        let size = session.size
        #expect(session.resize(size, preserving: &selections) == false)
        #expect(selections == [original])
        #expect(session.close() == true)
        #expect(session.resize(try liveSize(3, 2), preserving: &selections) == false)
        #expect(selections == [original])
        #expect(session.size == size)
    }
}
