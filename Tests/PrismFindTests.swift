// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismFindCountsNonoverlappingMatchesFromTheBeginning() throws {
        let document = PrismFindDocument(
            rows: [("AAAAA", 0, false, false), ("aa", 3, false, false)], first: 0, height: 2)
        var options = TerminalFindOptions(caseSensitive: true)
        let last = try #require(
            try document.find("AA", settings: options, forward: false, after: nil))
        #expect(last.selection == NSRange(location: 2, length: 2))
        let other = try #require(
            try document.find("AA", settings: options, forward: false, after: last.occurrence))
        #expect(other.selection == NSRange(location: 0, length: 2))
        #expect(
            try document.find("AA", settings: options, forward: true, after: last.occurrence)
                == other)
        options.wholeWord = true
        #expect(try document.find("AA", settings: options, forward: false, after: nil) == nil)
        options.caseSensitive = false
        let word = try #require(
            try document.find("AA", settings: options, forward: true, after: nil))
        #expect(word.selection == NSRange(location: 6, length: 2))
    }

    @Test
    func prismFindDistinguishesOccurrencesInsideTheSameGrapheme() throws {
        let document = PrismFindDocument(
            rows: [("e\u{301}x", 0, false, false)], first: 0, height: 1)
        let options = TerminalFindOptions(regex: true)
        var occurrence: NSRange?
        for index in 0..<3 {
            let result = try #require(
                try document.find(".", settings: options, forward: true, after: occurrence))
            occurrence = result.occurrence
            #expect(occurrence?.location == index)
            let selected =
                index == 2 ? NSRange(location: 2, length: 1) : NSRange(location: 0, length: 2)
            #expect(result.selection == selected)
        }
        #expect(try document.find("^", settings: options, forward: true, after: nil) == nil)
    }

    @Test
    func prismFindMapsWideWrapsAndHardBreaksToTheViewport() throws {
        let rows: [PrismFindDocument.Row] = [
            ("12C", 1, false, false), ("界x", 1, true, true), ("later", 0, false, false),
        ]
        let document = PrismFindDocument(rows: rows, first: 1, height: 2)
        let options = TerminalFindOptions()
        let hit = try #require(
            try document.find("C界x", settings: options, forward: true, after: nil))
        #expect(hit.scroll == 1)
        #expect(hit.selection == NSRange(location: 2, length: 4))
        #expect(try document.find("xlater", settings: options, forward: true, after: nil) == nil)
        let start = PrismFindDocument(rows: rows, first: 0, height: 2)
        let next = try #require(
            try start.find("later", settings: options, forward: true, after: nil))
        #expect(next.scroll == -1)
        #expect(next.selection == NSRange(location: 3, length: 5))
    }

    @Test(arguments: [true, false])
    func prismFindMarginGapSelectsACellWithoutCopyingLayout(literal: Bool) throws {
        let view = PrismTerminalView(frame: NSRect(x: 0, y: 0, width: 180, height: 120))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        view.findPasteboard = board
        let prefix = literal ? "C " : "C"
        view.show(
            [prismLine(prefix), prismLine("A")], cursor: nil, joins: [false, true])
        view.useFindDocument {
            PrismFindDocument(
                rows: [(prefix, literal ? 0 : 1, false, false), ("A", 1, true, false)],
                first: 0, height: 2)
        }
        try #require(board.setString(" ", forType: .string))
        view.performFindPanelAction(prismFindItem(.previous))
        #expect(view.selectedRange() == NSRange(location: 1, length: 1))
        #expect(view.accessibilityValue() == prefix + "A")
        #expect(view.accessibilitySelectedText() == (literal ? " " : ""))
        #expect(view.accessibilitySelectedTextRange().length == (literal ? 1 : 0))
        #expect(
            view.validateMenuItem(
                NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")))
    }

    @Test
    func prismFindSkipsTallerOccurrencesOnBothSidesOfAVisibleMatch() throws {
        let tall: [PrismFindDocument.Row] = [
            ("xxxA", 0, false, false), ("BCDE", 0, true, false), ("F", 3, true, false),
        ]
        let fits: [PrismFindDocument.Row] = [("ABCD", 0, false, false), ("EF", 2, true, false)]
        let page = PrismFindDocument(rows: tall + fits + tall, first: 3, height: 2)
        for forward in [true, false] {
            let match = try #require(
                try page.find(
                    "ABCDEF", settings: TerminalFindOptions(), forward: forward, after: nil))
            #expect(match.scroll == 0)
            #expect(match.selection == NSRange(location: 0, length: 7))
        }
    }

    @Test
    func prismFindRebasesItsOccurrenceWhenHistoryLeavesThePage() throws {
        let view = PrismTerminalView(frame: NSRect(x: 0, y: 0, width: 180, height: 120))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        view.findPasteboard = board
        let text = "one one"
        view.show([prismLine(text)], cursor: nil)
        var history = ["longer than the occurrence"]
        view.useFindDocument {
            PrismFindDocument(
                rows: (history + [text]).map { ($0, 0, false, false) }, first: history.count,
                height: 1)
        }
        try #require(board.setString("one", forType: .string))
        view.performFindPanelAction(prismFindItem(.next))
        #expect(view.selectedRange() == NSRange(location: 0, length: 3))
        history = []
        view.performFindPanelAction(prismFindItem(.next))
        #expect(view.selectedRange() == NSRange(location: 4, length: 3))
    }

    @Test
    func prismViewReadingUsesLogicalTextAndUTF16Ranges() throws {
        let view = PrismTerminalView(frame: NSRect(x: 0, y: 0, width: 260, height: 120))
        let lines = ["a🙂", "b", "c"].map(prismLine)
        view.show(lines, cursor: nil, joins: [false, true, false])
        view.setSelectedRange(NSRange(location: 1, length: 6))
        let expected = NSRange(location: 1, length: 5)
        #expect(view.accessibilityNumberOfCharacters() == 6)
        #expect(view.accessibilityVisibleCharacterRange() == NSRange(location: 0, length: 6))
        #expect(view.accessibilitySelectedTextRanges() == [NSValue(range: expected)])
        #expect(view.accessibilityString(for: expected) == "🙂b\nc")
        #expect(view.accessibilityString(for: NSRange(location: 1, length: Int.max)) == nil)
        #expect(view.selectedPlainText == "🙂b\nc")
        view.show(lines, cursor: nil, joins: [false, false, false])
        #expect(view.selectedPlainText == nil)
        #expect(view.accessibilityValue() == "a🙂\nb\nc")
    }

    private func prismLine(_ text: String) -> [PrismViewCell] {
        text.map { PrismViewCell(text: String($0)) }
    }

    private func prismFindItem(_ action: NSFindPanelAction) -> NSMenuItem {
        let item = NSMenuItem()
        item.tag = Int(action.rawValue)
        return item
    }
}

extension TerminalWindowTests {
    @Test
    func prismFindFieldNavigatesAndDismissesWithoutTerminalInput() throws {
        let view = PrismTerminalView(frame: NSRect(x: 0, y: 0, width: 124, height: 180))
        let window = NSWindow(
            contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let board = NSPasteboard.withUniqueName()
        defer {
            window.close()
            board.releaseGlobally()
        }
        view.findPasteboard = board
        window.contentView = view
        try #require(window.makeFirstResponder(view))
        view.show([prismLine("one TWO one")], cursor: nil)
        view.useFindDocument {
            PrismFindDocument(rows: [("one TWO one", 0, false, false)], first: 0, height: 1)
        }
        view.onInput = { _ in Issue.record("Find reached the child") }
        view.performFindPanelAction(prismFindItem(.next))
        let bar = try #require(view.subviews.compactMap { $0 as? TerminalFindControls }.first)
        let field = try #require(findSearchField(in: bar))
        try checkPrismFindOptions(view: view, field: field, bar: bar)
        try checkPrismFindNavigation(view: view, field: field, bar: bar)
    }

    private func checkPrismFindOptions(
        view: PrismTerminalView, field: NSSearchField, bar: TerminalFindControls
    ) throws {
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
        try chooseFindItem("Regular Expression", in: field)
        try replaceFindQuery("[", in: field)
        #expect(visibleFindFeedback(in: bar).map(\.stringValue) == [invalidPatternMessage])
        try replaceFindQuery("T.O", in: field)
        #expect(view.selectedPlainText == "TWO")
        try chooseFindItem("Regular Expression", in: field)
        #expect(view.selectedPlainText == nil)
        try replaceFindQuery("", in: field)
        #expect(visibleFindFeedback(in: bar).isEmpty)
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
        view.performFindPanelAction(prismFindItem(.next))
        #expect(view.selectedRange().location == 8)
        view.performFindPanelAction(prismFindItem(.previous))
        #expect(view.selectedRange().location == 0)
        view.setSelectedRange(NSRange(location: 4, length: 3))
        view.performFindPanelAction(prismFindItem(.setFindString))
        #expect(view.findPasteboard.string(forType: .string) == "TWO")
        #expect(!bar.isHidden && field.stringValue == "TWO")
        #expect(field.currentEditor() === view.window?.firstResponder)
        try chooseFindItem("Done", in: field)
        view.performFindPanelAction(prismFindItem(.showFindPanel))
        #expect(field.currentEditor() === view.window?.firstResponder)
    }
}
