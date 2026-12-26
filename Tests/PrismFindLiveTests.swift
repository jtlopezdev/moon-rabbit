// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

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
        let app = AppFixture(shellFixture("IFS= read -r line"), makeSession: startupSession)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try app.splitPane(.below, in: controller)
        window.setFrame(NSRect(origin: window.frame.origin, size: window.minSize), display: true)
        try #require(window.frame.size == window.minSize)
        let view = try #require(controller.terminalView as? PrismTerminalView)
        try app.press("f", keyCode: 3, in: window)
        let bar = try #require(view.subviews.compactMap { $0 as? TerminalFindControls }.first)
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
        let app = AppFixture(plan, makeSession: startupSession)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let session = try #require(controller.activePane.session as? PrismSession)
        let view = session.terminal
        try await waitFor("scrollback to fill") { view.string.contains("latest line") }
        try #require(!view.string.contains("archive"))
        try findArchive(in: view, app: app)
        #expect(session.isScrolledBack)
        try app.performHistoryItem("Return to Live")
        #expect(!session.isScrolledBack && view.string.contains("latest line"))
        try app.type("x", keyCode: 7, in: view)
        try app.type("\r", keyCode: 36, in: view)
        try await waitFor("only the intended input") { view.string.contains("reply<x>") }
    }

    private func findArchive(in view: PrismTerminalView, app: AppFixture) throws {
        let window = try #require(view.window)
        selectMenuSource(window, in: app)
        try app.press("f", keyCode: 3, in: window)
        let field = try #require(findSearchField(in: view))
        try replaceFindQuery("archive", in: field)
        let editor = try #require(field.currentEditor())
        try app.type("\u{1b}", keyCode: 53, in: editor)
        #expect(window.firstResponder === view)
        #expect(view.accessibilityValue()?.contains("archive marker") == true)
        #expect(view.accessibilitySelectedText() == "archive")
        #expect(app.findPasteboard.string(forType: .string) == "archive")
    }
}
