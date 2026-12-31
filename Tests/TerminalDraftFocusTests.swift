// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func exactPromptDuringReviewShowsTheBytesAndRetiresInsertion() async throws {
        let split = try await pairedSplit(size: NSSize(width: 720, height: 482))
        let (reader, draft) = try split.fixture.openQuestion()
        try draft.editQuestion("Why?")
        try #require(draft.disclosure.scroll.isHidden)
        let stale = try split.review()
        try #require(reader.status.stringValue == "Ready to insert. No text sent.")
        try split.perform(.control("Exact prompt"))
        try split.checkInspection(draft: draft, reader: reader)
        stale.performClick(nil)
        await drainTerminalCallbacks()
        try split.checkInspection(draft: draft, reader: reader)
        let fresh = try split.review()
        try #require(fresh !== stale)
        try split.checkUndisclosed()
    }

    @Test
    func pairedResizeNeverLeavesTypingInAHiddenTerminal() async throws {
        let split = try makeSharingSplit()
        let window = split.window
        window.setContentSize(NSSize(width: 980, height: 772))
        try await split.pair()
        let draft = try split.ask()
        let panel = try #require(window.sharingSidebar?.panel)
        let agent = split.destination
        try #require(!agent.isHidden && panel.expanded)
        try #require(window.makeFirstResponder(agent))
        window.setContentSize(NSSize(width: 720, height: 380))
        window.contentView?.layoutSubtreeIfNeeded()
        try #require(!agent.isHidden && window.firstResponder === agent)
        try #require(!panel.expanded)
        try split.checkCompactFocus(draft: draft, panel: panel)
        try split.perform(.expect(.undisclosed), .type(.x, in: agent))
        try await verifyPastedBytes(Data([120]), at: split.bytes)
    }

    @Test
    func reviewRevokesOnSheetAndAfterReturningToTheQuestion() async throws {
        let split = try await pairedSplit()
        let draft = try split.ask()
        let old = try split.review()
        let sheet = NSWindow()
        split.window.beginSheet(sheet, completionHandler: nil)
        try #require(split.window.attachedSheet === sheet)
        try split.perform(.click(old), .expect(.undisclosed))
        split.window.endSheet(sheet)
        try await waitFor("the sheet to detach") { split.window.attachedSheet == nil }
        try #require(split.window.makeFirstResponder(split.recipient.view))
        try split.perform(.click(old), .expect(.undisclosed), .control("Show Draft"))
        try split.checkRetiredAction(draft: draft)
    }
}

extension SharingSplit {
    fileprivate func checkInspection(draft: TerminalSelectionSharing, reader: TerminalReading)
        throws
    {
        let panel = try #require(reader.sidebar?.panel)
        let text = try draft.promptView()
        try #require(panel.expanded && !text.isHiddenOrHasHiddenAncestor)
        try #require(
            text.visibleRect.height > 0 && text.string.utf8.elementsEqual(draft.prompt.utf8))
        try #require(window.firstResponder === reader.textView)
        try #require(alertButton("Insert Draft", in: panel) == nil && panel.approval == nil)
        try #require(reader.status.stringValue == "Review again before inserting.")
        try #require(try control("Review Draft").isEnabled)
        try checkUndisclosed()
    }

    fileprivate func checkCompactFocus(draft: TerminalSelectionSharing, panel: TerminalDraftPanel)
        throws
    {
        let agent = destination
        try app.press(
            "a", keyCode: UInt16(kVK_ANSI_A), in: window, modifiers: [.option, .command])
        let editor = try draft.editQuestion()
        try #require(window.firstResponder === editor && panel.expanded && agent.isHidden)
        editor.insertText("Edited", replacementRange: editor.selectedRange())
        try #require(draft.question.stringValue.contains("Edited"))
        try app.type(.escape, in: editor)
        #expect(!panel.expanded && !agent.isHidden)
        #expect(window.firstResponder === agent)
        #expect(human.process.sendCount == 1)
    }

    fileprivate func checkRetiredAction(draft: TerminalSelectionSharing) throws {
        let stale = try review()
        try perform(.control("Show Draft"))
        draft.question.selectText(nil)
        try draft.editQuestion("New question")
        let fresh = try review()
        try #require(stale !== fresh)
        try perform(.click(stale), .expect(.undisclosed))
        try #require(panel?.approval != nil)
        controller.focusOtherPane()
        controller.focusOtherPane()
        try perform(.click(fresh), .expect(.undisclosed))
        #expect(recipientWrites == 0)
    }
}
