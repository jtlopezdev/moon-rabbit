// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func findTakesTwoStepsThroughOneCellWithoutSplittingTheAccessibleSelection() async throws {
        let accent = "e\u{301}"
        let line = accent + "x"
        let app = try HostedCommandWindow(.prompt("'%s' '\(line)'")).scoped()
        let (pane, field) = try await openRegexSearch(for: line, app: app)
        try replaceFindQuery(".", in: field)
        let editor = try #require(field.currentEditor())
        try await pane.expectRegexStep(1, text: accent, at: 0)
        try app.key(.return, in: editor)
        try await pane.expectRegexStep(2, text: accent, at: 0)
        try app.key(.return, in: editor)
        try await pane.expectRegexStep(3, text: "x", at: accent.utf16.count)
        try chooseFindItem("Find Previous", in: field)
        try await pane.expectRegexStep(2, text: accent, at: 0)
        try chooseFindItem("Find Previous", in: field)
        try await pane.expectRegexStep(1, text: accent, at: 0)
        try chooseFindItem("Find Previous", in: field)
        try await pane.expectRegexStep(3, text: "x", at: accent.utf16.count)
        #expect(field.currentEditor() === editor)
    }

    @Test
    func reopeningFindKeepsTheExactExpressionAndReportsTheMiss() async throws {
        let line = "\u{e9}"
        let app = try HostedCommandWindow(.prompt("'%s' '\(line)'")).scoped()
        let (pane, field) = try await openRegexSearch(for: line, app: app)
        try replaceFindQuery(line, in: field)
        try await pane.waitForFind()
        try #require(pane.accessibilitySelectedText() == line)
        let expression = "e\u{301}"
        try replaceFindQuery(expression, in: field)
        try await pane.expectNoRegexMatch(expression, field: field)
        let editor = try #require(field.currentEditor())
        try app.key(.escape, in: editor)
        #expect(pane.window?.firstResponder === pane)
        let reopened = try openFindField(in: pane, app: app)
        try await pane.expectNoRegexMatch(expression, field: reopened)
    }

    private func openRegexSearch(for text: String, app: HostedCommandWindow) async throws
        -> (PrismTerminalView, NSSearchField)
    {
        let pane = app.controller.terminal
        try await waitFor("the exact text in the first cell") {
            pane.visibleRowsText(0..<1).first?.utf8.elementsEqual(text.utf8) == true
        }
        let field = try openFindField(in: pane, app: app)
        try chooseFindItem("Regular Expression", in: field)
        let bar = try activeFindBar(in: pane)
        try #require(bar.settings.regex)
        return (pane, field)
    }
}

extension PrismTerminalView {
    fileprivate func expectRegexStep(_ index: Int, text: String, at start: Int) async throws {
        try await waitForFind()
        #expect(accessibilityInsertionPointLineNumber() == 0, "Regex step \(index)")
        #expect(accessibilitySelectedText() == text)
        #expect(
            accessibilitySelectedTextRange()
                == NSRange(location: start, length: text.utf16.count))
    }

    fileprivate func expectNoRegexMatch(_ query: String, field: NSSearchField) async throws {
        try await waitForFind()
        let bar = try activeFindBar(in: self)
        #expect(bar.settings.regex)
        #expect(field.stringValue.utf8.elementsEqual(query.utf8))
        #expect(visibleFindFeedback(in: bar).map(\.stringValue) == ["No matches"])
        #expect(selectedPlainText == nil)
        #expect(accessibilitySelectedTextRange().length == 0)
        #expect(field.currentEditor() === window?.firstResponder)
    }
}
