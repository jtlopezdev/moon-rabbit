// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func findTakesTwoStepsThroughOneCellWithoutSplittingTheAccessibleSelection() async throws {
        let accent = "e\u{301}"
        let line = accent + "x"
        let app = try HostedCommandWindow(shellFixture("printf '%s' '\(line)'; IFS= read -r line"))
        defer { app.close() }
        let (pane, field) = try await openRegexSearch(for: line, app: app)
        try replaceFindQuery(".", in: field)
        let editor = try #require(field.currentEditor())
        expectRegexStep(1, text: accent, at: 0, in: pane)
        try app.key(.return, in: editor)
        expectRegexStep(2, text: accent, at: 0, in: pane)
        try app.key(.return, in: editor)
        expectRegexStep(3, text: "x", at: accent.utf16.count, in: pane)
        try chooseFindItem("Find Previous", in: field)
        expectRegexStep(2, text: accent, at: 0, in: pane)
        try chooseFindItem("Find Previous", in: field)
        expectRegexStep(1, text: accent, at: 0, in: pane)
        #expect(field.currentEditor() === editor)
    }

    private func expectRegexStep(
        _ index: Int, text: String, at start: Int, in pane: LocalProcessTerminalView
    ) {
        let summary = pane.searchMatchSummary(".", options: SearchOptions(regex: true))
        #expect(summary.index == index && summary.total == 3)
        #expect(pane.accessibilitySelectedText() == text)
        #expect(
            pane.accessibilitySelectedTextRange()
                == NSRange(location: start, length: text.utf16.count))
    }

    @Test
    func reopeningFindKeepsTheExactExpressionAndReportsTheMiss() async throws {
        let line = "\u{e9}"
        let app = try HostedCommandWindow(shellFixture("printf '%s' '\(line)'; IFS= read -r line"))
        defer { app.close() }
        let (pane, field) = try await openRegexSearch(for: line, app: app)
        try replaceFindQuery(line, in: field)
        try #require(pane.accessibilitySelectedText() == line)
        let expression = "e\u{301}"
        try replaceFindQuery(expression, in: field)
        try expectNoRegexMatch(expression, in: pane, field: field)
        let editor = try #require(field.currentEditor())
        try app.key(.escape, in: editor)
        #expect(pane.window?.firstResponder === pane)
        let reopened = try openFindField(in: pane, app: app)
        try expectNoRegexMatch(expression, in: pane, field: reopened)
    }

    private func openRegexSearch(for text: String, app: HostedCommandWindow) async throws
        -> (LocalProcessTerminalView, NSSearchField)
    {
        let pane = app.controller.terminal
        try await waitFor("the exact text in the first cell") {
            pane.visibleRowsText(0..<1).first?.utf8.elementsEqual(text.utf8) == true
        }
        let field = try openFindField(in: pane, app: app)
        try chooseFindItem("Regular Expression", in: field)
        let bar = try activeFindBar(in: pane)
        try #require(bar.options.regex)
        return (pane, field)
    }

    private func expectNoRegexMatch(
        _ query: String, in pane: LocalProcessTerminalView, field: NSSearchField
    ) throws {
        let bar = try activeFindBar(in: pane)
        #expect(bar.options.regex)
        #expect(field.stringValue.utf8.elementsEqual(query.utf8))
        #expect(visibleFindFeedback(in: bar).map(\.stringValue) == ["No matches"])
        #expect(pane.getSelection() == nil)
        #expect(pane.accessibilitySelectedTextRange().length == 0)
        #expect(field.currentEditor() === pane.window?.firstResponder)
    }
}
