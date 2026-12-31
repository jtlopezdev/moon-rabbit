// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismFindCountsNonoverlappingMatchesFromTheBeginning() throws {
        let document = PrismFindDocument(
            rows: [("AAAAA", 0, false, false), ("aa", 3, false, false)], first: 0, height: 2)
        var options = TerminalFindOptions(caseSensitive: true)
        let last = try document.requireHit("AA", settings: options, forward: false)
        #expect(last.selection == NSRange(2..<4))
        let other = try document.requireHit(
            "AA", settings: options, forward: false, after: last.occurrence)
        #expect(other.selection == NSRange(0..<2))
        #expect(
            try document.find("AA", settings: options, forward: true, after: last.occurrence)
                == other)
        options.wholeWord = true
        #expect(try document.find("AA", settings: options, forward: false, after: nil) == nil)
        options.caseSensitive = false
        let word = try document.requireHit("AA", settings: options)
        #expect(word.selection == NSRange(6..<8))
    }

    @Test
    func prismFindDistinguishesOccurrencesInsideTheSameGrapheme() throws {
        let document = PrismFindDocument(
            rows: [("e\u{301}x", 0, false, false)], first: 0, height: 1)
        let options = TerminalFindOptions(regex: true)
        var occurrence: NSRange?
        for index in 0..<3 {
            let result = try document.requireHit(".", settings: options, after: occurrence)
            occurrence = result.occurrence
            #expect(occurrence?.location == index)
            let selected =
                index == 2 ? NSRange(2..<3) : NSRange(0..<2)
            #expect(result.selection == selected)
        }
        #expect(try document.find("^", settings: options, forward: true, after: nil) == nil)
    }

    typealias FindResult = (scroll: Int, selection: Range<Int>, absent: String?)

    enum FindPage {
        case wide, tall

        static let cases: [(FindPage, Int, String, Bool, FindResult)] = [
            (.wide, 1, "C界x", true, (1, 2..<6, "xlater")),
            (.wide, 0, "later", true, (-1, 3..<8, nil)),
            (.tall, 3, "ABCDEF", true, (0, 0..<7, nil)),
            (.tall, 3, "ABCDEF", false, (0, 0..<7, nil)),
        ]

        var rows: [PrismFindDocument.Row] {
            if self == .wide {
                return [
                    ("12C", 1, false, false), ("界x", 1, true, true), ("later", 0, false, false),
                ]
            }
            let tall = [("xxxA", 0, false, false), ("BCDE", 0, true, false), ("F", 3, true, false)]
            let fits = [("ABCD", 0, false, false), ("EF", 2, true, false)]
            return tall + fits + tall
        }
    }

    @Test(arguments: FindPage.cases)
    func prismFindFitsTheVisibleRows(
        _ page: FindPage, first: Int, query: String, forward: Bool,
        expected: FindResult
    ) throws {
        let document = PrismFindDocument(rows: page.rows, first: first, height: 2)
        let options = TerminalFindOptions()
        let hit = try document.requireHit(query, settings: options, forward: forward)
        #expect(hit.scroll == expected.scroll)
        #expect(hit.selection == NSRange(expected.selection))
        if let absent = expected.absent {
            #expect(try document.find(absent, settings: options, forward: true, after: nil) == nil)
        }
    }

    @Test(arguments: [true, false])
    func prismFindMarginGapSelectsACellWithoutCopyingLayout(literal: Bool) throws {
        let view = PrismTerminalView(180, 120)
        let board = privatePasteboard()
        view.findPasteboard = board
        let prefix = literal ? "C " : "C"
        view.showRows(prefix, "A", joins: [false, true])
        view.searchRows((prefix, literal ? 0 : 1, false, false), ("A", 1, true, false))
        try #require(board.setString(" ", forType: .string))
        view.findAction(.previous, selecting: 1..<2)
        #expect(view.accessibilityValue() == prefix + "A")
        #expect(view.accessibilitySelectedText() == (literal ? " " : ""))
        #expect(view.accessibilitySelectedTextRange().length == (literal ? 1 : 0))
        #expect(
            view.validateMenuItem(
                NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")))
    }

    @Test
    func prismFindRebasesItsOccurrenceWhenHistoryLeavesThePage() throws {
        let view = PrismTerminalView(180, 120)
        let board = privatePasteboard()
        view.findPasteboard = board
        let text = "one one"
        view.showRows(text)
        var history = ["longer than the occurrence"]
        view.searchRows((text, 0, false, false), history: history)
        try #require(board.setString("one", forType: .string))
        view.findAction(.next, selecting: 0..<3)
        history = []
        view.findAction(.next, selecting: 4..<7)
    }

    @Test
    func prismViewReadingUsesLogicalTextAndUTF16Ranges() throws {
        let view = PrismTerminalView(260, 120)
        let lines = ["a🙂", "b", "c"].map(prismLine)
        view.show(lines, cursor: nil, joins: [false, true, false])
        view.select(1..<7)
        let expected = NSRange(1..<6)
        #expect(view.accessibilityNumberOfCharacters() == 6)
        #expect(view.accessibilityVisibleCharacterRange() == NSRange(0..<6))
        #expect(view.accessibilitySelectedTextRanges() == [NSValue(range: expected)])
        #expect(view.accessibilityString(for: expected) == "🙂b\nc")
        #expect(view.accessibilityString(for: NSRange(location: 1, length: Int.max)) == nil)
        #expect(view.selectedPlainText == "🙂b\nc")
        view.show(lines, cursor: nil, joins: [false, false, false])
        #expect(view.selectedPlainText == nil)
        #expect(view.accessibilityValue() == "a🙂\nb\nc")
    }

}

extension TerminalWindowTests {
    @Test
    func prismFindFieldNavigatesAndDismissesWithoutTerminalInput() async throws {
        let view = PrismTerminalView(124, 180)
        let board = privatePasteboard()
        view.findPasteboard = board
        try focusedPrismWindow(for: view)
        view.showRows("one TWO one")
        view.searchRows(("one TWO one", 0, false, false))
        view.onInput = { _ in Issue.record("Find reached the child") }
        view.findAction(.next)
        let bar = try #require(view.findBar)
        let field = try #require(findSearchField(in: bar))
        try await checkPrismFindOptions(view: view, field: field, bar: bar)
        try checkPrismFindNavigation(view: view, field: field, bar: bar)
    }

    private func checkPrismFindOptions(
        view: PrismTerminalView, field: NSSearchField, bar: TerminalFindControls
    ) async throws {
        try replaceFindQuery("zzz", in: field)
        #expect(view.selectedPlainText == nil)
        #expect(view.findPasteboard.string(forType: .string) == "zzz")
        view.layoutSubtreeIfNeeded()
        #expect(view.bounds.contains(bar.frame))
        let children = try #require(view.accessibilityChildren() as? [NSCell])
        #expect(children.contains { $0 === field.cell })
        #expect(children.contains { $0.accessibilityValue() as? String == "No matches" })
        #expect(visibleFindFeedback(in: bar).map(\.stringValue) == ["No matches"])
        let feedback = try #require(visibleFindFeedback(in: bar).first)
        #expect(feedback.bounds.width < field.bounds.width)
        let gap =
            field.convert(field.bounds, to: bar).minY
            - feedback.convert(feedback.bounds, to: bar).maxY
        #expect(gap >= 6)
        try expectFeedbackContrast(feedback, in: bar)
        try await checkPrismFindPattern(view, field: field, bar: bar)
    }

    private func checkPrismFindNavigation(
        view: PrismTerminalView, field: NSSearchField, bar: TerminalFindControls
    ) throws {
        try replaceFindQuery("one", in: field)
        #expect(view.selectedRange().location == 0)
        try chooseFindItem("Find Previous", in: field)
        #expect(view.selectedRange().location == 8)
        try chooseFindItem("Find Next", in: field)
        #expect(view.selectedRange().location == 0)
        try chooseFindItem("Done", in: field)
        #expect(bar.isHidden && view.window?.firstResponder === view)
        #expect(view.accessibilityChildren()?.isEmpty == true)
        view.findAction(.next)
        #expect(view.selectedRange().location == 8)
        view.findAction(.previous)
        #expect(view.selectedRange().location == 0)
        view.select(4..<7)
        view.findAction(.setFindString)
        #expect(view.findPasteboard.string(forType: .string) == "TWO")
        #expect(!bar.isHidden && field.stringValue == "TWO")
        #expect(field.currentEditor() === view.window?.firstResponder)
        try chooseFindItem("Done", in: field)
        view.findAction(.showFindPanel)
        #expect(field.currentEditor() === view.window?.firstResponder)
    }
}
