// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    func checkPrismFindPattern(
        _ view: PrismTerminalView, field: NSSearchField, bar: TerminalFindControls
    ) async throws {
        try chooseFindItem("Regular Expression", in: field)
        try replaceFindQuery("[", in: field)
        try await view.waitForFind()
        #expect(visibleFindFeedback(in: bar).map(\.stringValue) == [invalidPatternMessage])
        try replaceFindQuery("T.O", in: field)
        try await view.waitForFind()
        #expect(view.selectedPlainText == "TWO")
        try chooseFindItem("Regular Expression", in: field)
        #expect(view.selectedPlainText == nil)
        try replaceFindQuery("", in: field)
        #expect(visibleFindFeedback(in: bar).isEmpty)
    }

    @Test
    func prismFindFitsTheShortestSplit() async throws {
        let app = try HostedCommandWindow(
            .waitingForInput, makeSession: startupSession
        ).scoped()
        let controller = app.controller
        let window = app.window
        try app.split(.below)
        window.setFrame(NSRect(origin: window.frame.origin, size: window.minSize), display: true)
        try #require(window.frame.size == window.minSize)
        let view = try #require(controller.terminalView as? PrismTerminalView)
        try app.openFind()
        let bar = try #require(view.findBar)
        let field = try #require(findSearchField(in: bar))
        try chooseFindItem("Regular Expression", in: field)
        for (query, message) in [("[", invalidPatternMessage), ("z", "No matches")] {
            try replaceFindQuery(query, in: field)
            try await view.waitForFind()
            view.layoutSubtreeIfNeeded()
            let label = try #require(visibleFindFeedback(in: bar).first)
            #expect(label.stringValue == message)
            #expect(view.bounds.contains(bar.frame))
            try expectFindFeedbackFits(label, in: bar)
        }
    }

    @Test
    func prismFindReachesHistoryAndReturnsInputToTheSameChild() async throws {
        let plan = shellFixture(
            #"""
            /bin/stty -echo || exit 1
            printf 'archive marker\n'
            /usr/bin/jot 140
            printf 'latest line\n'
            IFS= read -r line && printf 'reply<%s>\n' "$line"
            IFS= read -r finish
            """#)
        let app = try HostedCommandWindow(plan, makeSession: startupSession).scoped()
        let session = try #require(app.controller.activePane.session as? PrismSession)
        let view = session.terminal
        try await view.waitForText("latest line", for: "scrollback to fill")
        try #require(!view.string.contains("archive"))
        try findArchive(in: view, app: app)
        #expect(session.isScrolledBack)
        try app.command("Return to Live", in: "View").activate {
            !session.isScrolledBack && view.string.contains("latest line")
        }
        try app.type("x", in: view)
        try app.key(.return, in: view)
        try await view.waitForText("reply<x>", for: "only the intended input")
    }

    private func findArchive(in view: PrismTerminalView, app: HostedCommandWindow) throws {
        let window = try #require(view.window)
        try app.openFind()
        let field = try #require(findSearchField(in: view))
        try replaceFindQuery("archive", in: field)
        let editor = try #require(field.currentEditor())
        try app.key(.escape, in: editor)
        #expect(window.firstResponder === view)
        #expect(view.accessibilityValue()?.contains("archive marker") == true)
        #expect(view.accessibilitySelectedText() == "archive")
        #expect(view.findPasteboard.string(forType: .string) == "archive")
    }

    @Test
    func prismAccessibilityLineAndSelectionUseTheSameJoinedText() {
        let view = wrappedTextView()
        #expect(view.accessibilityValue() == "abcdef\nXYZ")
        #expect(view.accessibilityRange(forLine: 0) == NSRange(0..<7))
        #expect(view.accessibilityRange(forLine: 1) == NSRange(7..<10))
        #expect(view.accessibilityLine(for: 5) == 0)
        #expect(view.accessibilityLine(for: 9) == 1)
        for (index, text) in [(0, "abc"), (3, "def"), (7, "XYZ"), (2, "cde")] {
            let range = NSRange(location: index, length: 3)
            view.setAccessibilitySelectedTextRange(range)
            #expect(view.accessibilitySelectedTextRange() == range)
            #expect(view.accessibilitySelectedText() == text)
            #expect(view.accessibilityAttributedString(for: range)?.string == text)
            #expect(view.accessibilityInsertionPointLineNumber() == (index == 7 ? 1 : 0))
            #expect(view.accessibilityRange(for: index) == NSRange(location: index, length: 1))
        }
    }

    @Test
    func prismAccessibilityStyleAndRTFUseTheSameLogicalRange() throws {
        let view = wrappedTextView()
        view.show(
            [[prismCell("a")], [prismCell("b", underline: true)]],
            cursor: nil, joins: [false, true])
        let range = NSRange(1..<2)
        #expect(view.accessibilityStyleRange(for: 1) == range)
        #expect(view.accessibilityStyleRange(for: 2).location == NSNotFound)
        let data = try #require(view.accessibilityRTF(for: range))
        #expect(NSAttributedString(rtf: data, documentAttributes: nil)?.string == "b")
    }

    @Test
    func prismAccessibilityHandlesMultipleRangesAndRejectsUnknownPositions() {
        let view = wrappedTextView()
        let ranges = prismRanges(3..<5, 7..<10)
        view.setAccessibilitySelectedTextRanges(ranges)
        #expect(view.accessibilitySelectedTextRanges() == ranges)
        #expect(view.selectedPlainText == "de\nXYZ")
        let invalid = NSRange(location: NSNotFound, length: 0)
        view.setAccessibilitySelectedTextRange(invalid)
        view.setAccessibilitySelectedTextRanges([NSValue(range: invalid)])
        #expect(view.accessibilitySelectedTextRanges() == ranges)
        #expect(view.accessibilityRange(forLine: 2) == invalid)
        #expect(view.accessibilityRange(for: 11) == invalid)
        #expect(view.accessibilityLine(for: -1) == NSNotFound)
        #expect(view.accessibilityFrame(for: invalid) == .zero)
        #expect(view.accessibilityAttributedString(for: invalid) == nil)
    }

    @Test
    func prismAccessibilityLocatesTextOnTheOtherSideOfASoftWrap() throws {
        let view = wrappedTextView()
        let window = try focusedPrismWindow(for: view)
        view.layoutSubtreeIfNeeded()
        let range = NSRange(4..<5)
        let frame = view.accessibilityFrame(for: range)
        try #require(!frame.isEmpty)
        let center = NSPoint(x: frame.midX, y: frame.midY)
        #expect(view.accessibilityRange(for: center) == range)
        #expect(view.accessibilityString(for: range) == "e")
        let point = view.convert(window.convertPoint(fromScreen: center), from: nil)
        let cell = view.minimumViewportSize
        #expect(abs(point.x - cell.width * 0.75) < 1)
        #expect(abs(point.y - cell.height * 1.5) < 1)
    }

    private func wrappedTextView() -> PrismTerminalView {
        let view = PrismTerminalView(260, 180)
        view.showRows("abc", "def", "XYZ", joins: [false, true, false])
        return view
    }
}
