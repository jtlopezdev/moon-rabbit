// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import AppKitTesting
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func findFeedbackKeepsTheQuerySelectedForReplacement() throws {
        let recorder = AnnouncementRecorder()
        weak var expectedWindow: NSWindow?
        func announce(_ window: NSWindow, _ text: String) {
            // The recorder filters out requests sent to a different window.
            #expect(window === expectedWindow)
            recorder.record(window, text)
        }
        let bar = TerminalFindControls(windowIsKey: { _ in true }, announce: announce)
        let host = try AppKitHost(bar, size: NSSize(width: 320, height: 52))
        defer { host.close() }
        expectedWindow = bar.window
        let query = "café 🐇"
        bar.searchText = query
        bar.focusSearchField()
        let field = try host.searchField("Find in Terminal")
        try expectSelectedQuery(query, in: field)
        #expect(try recorder.messages(in: host).isEmpty)
        for _ in 0..<2 {
            bar.setFindStatus(.notFound)
            try expectFindFailure(in: host, recorder: recorder)
            try expectSelectedQuery(query, in: field)
        }
        try host.typePrintableASCII("oo")
        #expect(try host.searchField("Find in Terminal").atLookup.value == "oo")
        #expect(bar.searchText == "oo")
        #expect(try recorder.messages(in: host) == ["No matches"])
    }

    private func expectSelectedQuery(_ query: String, in field: Element) throws {
        try #require(try field.isFocused)
        let selection = try field.textSelection
        #expect(selection.text == query)
        #expect(selection.range == NSRange(location: 0, length: query.utf16.count))
    }

    private func expectFindFailure(in host: AppKitHost, recorder: AnnouncementRecorder) throws {
        let feedback = try host.staticText("No matches")
        #expect(feedback.atLookup.value == "No matches")
        #expect(try feedback.textLayout.isFullyVisible)
        #expect(try recorder.messages(in: host) == ["No matches"])
    }

    @Test
    func narrowPanesGiveFindRoomBeforeRestoringTheUsualInsets() {
        let terminal = NSView()
        let pane = TerminalPaneChrome(terminal: terminal)
        for (width, expected) in [
            (110, 110), (112, 112), (124, 112), (125, 112), (140, 112), (141, 113),
        ] {
            pane.setFrameSize(NSSize(width: width, height: 150))
            pane.layoutSubtreeIfNeeded()
            #expect(terminal.frame.width == CGFloat(expected))
            #expect(pane.bounds.contains(terminal.frame))
        }
    }

    @Test
    func growingShortPanesNeverShrinksTheFindViewport() {
        let terminal = NSView()
        let pane = TerminalPaneChrome(terminal: terminal)
        for (height, expected) in [(50, 50), (52, 52), (53, 52), (54, 52), (74, 52), (75, 53)] {
            pane.setFrameSize(NSSize(width: 260, height: height))
            pane.layoutSubtreeIfNeeded()
            #expect(terminal.frame.height == CGFloat(expected))
            #expect(pane.bounds.contains(terminal.frame))
        }
    }

    var invalidPatternMessage: String {
        "Invalid regular expression. Turn it off."
    }

    func observeFindFeedback(
        in pane: LocalProcessTerminalView, keyWindow: Bool,
        record: @escaping @MainActor (String) -> Void
    ) {
        pane.findBarProvider = {
            TerminalFindControls(
                windowIsKey: { _ in keyWindow }, announce: { _, text in record(text) })
        }
    }

    @Test(arguments: [SplitDirection.right, .below])
    func findSuggestionRecoversTheSameQueryWithoutTakingFocus(split: SplitDirection) async throws {
        let app = AppFixture(shellFixture("printf 'review [ready]\\n'; IFS= read -r line"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try app.splitPane(split, in: controller)
        let pane = controller.terminal
        var messages: [String] = []
        observeFindFeedback(in: pane, keyWindow: true) { messages.append($0) }
        try await waitFor("the literal bracket") {
            pane.visibleRowsText(0..<1) == ["review [ready]"]
        }
        window.setContentSize(NSSize(width: 320, height: 256))
        #expect(window.contentView?.bounds.size == NSSize(width: 320, height: 256))
        try app.press("f", keyCode: UInt16(kVK_ANSI_F), in: window)
        let bar = try activeFindBar(in: pane)
        try correctInvalidPattern(in: bar, app: app) { messages }
        #expect(pane.accessibilitySelectedText() == "[")
        #expect(controller.terminal === pane)
        let editor = try #require(window.firstResponder as? NSTextView)
        try app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: editor)
        #expect(window.accessibilityFocusedUIElement as? NSView === pane)
    }

    private func correctInvalidPattern(
        in bar: NSView, app: AppFixture, messages: () -> [String]
    ) throws {
        let field = try #require(findSearchField(in: bar))
        let editor = try #require(field.currentEditor() as? NSTextView)
        try chooseFindItem("Regular Expression", in: field)
        try app.type("[", keyCode: UInt16(kVK_ANSI_LeftBracket), in: editor)
        #expect(messages() == [invalidPatternMessage])
        #expect(field.currentEditor() === editor)
        bar.window?.contentView?.layoutSubtreeIfNeeded()
        try expectFindFeedbackFits(#require(visibleFindFeedback(in: bar).first), in: bar)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: editor)
        #expect(messages() == [invalidPatternMessage])
        #expect(visibleFindFeedback(in: bar).map(\.stringValue) == [invalidPatternMessage])
        try chooseFindItem("Regular Expression", in: field)
        #expect(field.currentEditor() === editor)
        #expect(field.stringValue == "[")
        #expect(visibleFindFeedback(in: bar).isEmpty)
        #expect(messages() == [invalidPatternMessage])
    }
}
