// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKitTesting
import Carbon.HIToolbox

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func findKeepsTypedQueriesLiteralWhenFocusLeaves() throws {
        let bar = TerminalFindControls()
        let host = try AppKitHost(bar, size: NSSize(width: 320, height: 52)).scoped()
        let window = try #require(bar.window)
        let shared = try #require(window.fieldEditor(true, for: nil) as? NSTextView)
        let originalChecks = shared.enabledTextCheckingTypes
        let field = try host.searchField("Find in Terminal")
        for query in [#"term.*--"log""#, "q"] {
            bar.focusSearchField()
            try expectSelectedQuery(bar.searchText, in: field)
            try field.typePrintableASCII(query)
            let editor = try #require(window.firstResponder as? NSTextView)
            #expect(editor !== shared)
            #expect(editor.enabledTextCheckingTypes == 0)
            #expect(shared.enabledTextCheckingTypes == originalChecks)
            try #require(window.makeFirstResponder(nil))
            #expect(try !field.isFocused)
            #expect(try host.searchField("Find in Terminal").atLookup.value == query)
            #expect(bar.searchText == query)
            #expect(shared.enabledTextCheckingTypes == originalChecks)
        }
    }

    @Test
    func findFeedbackKeepsTheQuerySelectedForReplacement() throws {
        let recorder = AnnouncementRecorder()
        let bar = TerminalFindControls(windowIsKey: { _ in true }, announce: recorder.record)
        let host = try AppKitHost(bar, size: NSSize(width: 320, height: 52))
        defer {
            let beforeClose = recorder.requestCount
            host.close()
            #expect(recorder.requestCount == beforeClose)
        }
        let query = "café 🐇"
        bar.searchText = query
        bar.focusSearchField()
        let field = try host.searchField("Find in Terminal")
        try expectSelectedQuery(query, in: field)
        try recorder.expectMessages([], in: host)
        for _ in 0..<2 {
            bar.showFeedback(.notFound)
            try expectFindFailure(in: host, recorder: recorder)
            try expectSelectedQuery(query, in: field)
        }
        try field.typePrintableASCII("oo")
        #expect(try host.searchField("Find in Terminal").atLookup.value == "oo")
        #expect(bar.searchText == "oo")
        #expect(try field.isFocused)
        try recorder.expectMessages(["No matches"], in: host)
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
        let layout = try feedback.textLayout
        #expect(layout.fitsWithoutClipping, "\(layout)")
        try recorder.expectMessages(["No matches"], in: host)
    }

    @Test
    func hostedPaneReservesTheMinimumFindViewport() throws {
        let terminal = NSView()
        let pane = TerminalPaneChrome(terminal: terminal)
        let host = try AppKitHost(pane, size: NSSize(width: 110, height: 150)).scoped()
        try #require(try host.contentSize == NSSize(width: 124, height: 150))
        #expect(terminal.frame == NSRect(x: 6, y: 11, width: 112, height: 128))

        let short = try host.requestContentSize(NSSize(width: 260, height: 50))
        try #require(short == NSSize(width: 260, height: 52))
        #expect(terminal.frame == NSRect(x: 14, y: 0, width: 232, height: 52))

        try host.resize(to: NSSize(width: 124, height: 52))
        #expect(terminal.frame == NSRect(x: 6, y: 0, width: 112, height: 52))
        try host.resize(to: NSSize(width: 125, height: 53))
        #expect(terminal.frame.size == NSSize(width: 112, height: 52))
        #expect(pane.bounds.contains(terminal.frame))
    }

    // A window would enlarge the smallest frames before the pane lays out its terminal.
    @Test
    func growingPanesReserveTheFindViewportBeforeRestoringInsets() throws {
        let terminal = NSView()
        let pane = TerminalPaneChrome(terminal: terminal)
        func check(_ size: NSSize, _ expected: NSSize) throws {
            pane.setFrameSize(size)
            pane.layoutSubtreeIfNeeded()
            try #require(pane.frame.size == size)
            #expect(terminal.frame.size == expected, "Pane size \(size)")
            #expect(pane.bounds.contains(terminal.frame))
        }
        for (width, expected) in [
            (110, 110), (112, 112), (124, 112), (125, 112), (140, 112), (141, 113),
        ] {
            try check(NSSize(width: width, height: 150), NSSize(width: expected, height: 128))
        }
        for (height, expected) in [(50, 50), (52, 52), (53, 52), (54, 52), (74, 52), (75, 53)] {
            try check(NSSize(width: 260, height: height), NSSize(width: 232, height: expected))
        }
    }

    var invalidPatternMessage: String {
        "Invalid regular expression. Turn it off."
    }

    func observeFindFeedback(in pane: PrismTerminalView, keyWindow: Bool)
        -> AnnouncementRecorder
    {
        let recorder = AnnouncementRecorder()
        pane.makeFindControls = { log in
            TerminalFindControls(
                log: log, windowIsKey: { _ in keyWindow }, announce: recorder.record)
        }
        return recorder
    }

    @Test(arguments: [SplitDirection.right, .below])
    func findSuggestionRecoversTheSameQueryWithoutTakingFocus(split: SplitDirection) async throws {
        let (app, controller, window) = try AppFixture(.prompt("'review [ready]\\n'")).openWindow()
        try app.splitPane(split, in: controller)
        let pane = controller.terminal
        let recorder = observeFindFeedback(in: pane, keyWindow: true)
        try await eventually(pane.visibleRowsText(0..<1), equals: ["review [ready]"])
        window.setContentSize(NSSize(width: 320, height: 256))
        #expect(window.contentView?.bounds.size == NSSize(width: 320, height: 256))
        try app.press(.find, in: window)
        let bar = try activeFindBar(in: pane)
        try await correctInvalidPattern(in: bar, app: app, recorder: recorder, window: window)
        #expect(pane.accessibilitySelectedText() == "[")
        #expect(controller.terminal === pane)
        let editor = try #require(window.firstResponder as? NSTextView)
        try app.type(.escape, in: editor)
        #expect(window.accessibilityFocusedUIElement as? NSView === pane)
        recorder.expectMessages([invalidPatternMessage], in: window)
    }

    private func correctInvalidPattern(
        in bar: NSView, app: AppFixture, recorder: AnnouncementRecorder, window: NSWindow
    ) async throws {
        let terminal = try #require(bar.superview as? PrismTerminalView)
        let field = try #require(findSearchField(in: bar))
        let editor = try #require(field.currentEditor() as? NSTextView)
        try chooseFindItem("Regular Expression", in: field)
        recorder.expectMessages([], in: window)
        try app.type("[", keyCode: UInt16(kVK_ANSI_LeftBracket), in: editor)
        try await terminal.waitForFind()
        recorder.expectMessages([invalidPatternMessage], in: window)
        #expect(field.currentEditor() === editor)
        bar.window?.contentView?.layoutSubtreeIfNeeded()
        try expectFindFeedbackFits(#require(visibleFindFeedback(in: bar).first), in: bar)
        try app.type(.enter, in: editor)
        try await terminal.waitForFind()
        recorder.expectMessages([invalidPatternMessage], in: window)
        #expect(visibleFindFeedback(in: bar).map(\.stringValue) == [invalidPatternMessage])
        try chooseFindItem("Regular Expression", in: field)
        #expect(field.currentEditor() === editor)
        #expect(field.stringValue == "[")
        #expect(visibleFindFeedback(in: bar).isEmpty)
        recorder.expectMessages([invalidPatternMessage], in: window)
    }

    @Test(arguments: [SplitDirection.right, .below], [true, false])
    func findRemainsVisibleAsTheDividerMoves(direction: SplitDirection, primary: Bool) async throws
    {
        let (app, controller, window) = try HostedCommandWindow(splitFixture).openWindow()
        try app.split(direction)
        if primary { try app.focusOtherPane() }
        let pane = controller.terminal
        let split = try #require(pane.superview?.superview as? NSSplitView)
        let divider = try #require(
            split.accessibilitySplitters()?.first as? any NSAccessibilityProtocol)
        try #require(divider.accessibilityRole() == .splitter)
        let size = direction.extent(in: split.bounds.size) - split.dividerThickness
        let initial = direction.extent(in: pane.bounds.size)
        try await expectHostedFindAtLimit(in: pane, app: app) {
            divider.setAccessibilityValue(NSNumber(value: primary ? 36 : size - 36))
        }
        #expect(direction.extent(in: pane.bounds.size) < initial)
        let editor = try #require(window.firstResponder as? NSTextView)
        window.setFrame(NSRect(origin: window.frame.origin, size: window.minSize), display: true)
        #expect(window.frame.size == window.minSize)
        try expectInvalidFindVisible(in: pane, editor: editor)
        #expect(split.visibleRect.contains(split.bounds))
        #expect(controller.terminal === pane)
    }
}
