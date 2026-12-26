// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func exactPromptDuringReviewShowsTheBytesAndRetiresInsertion() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        split.window.setContentSize(NSSize(width: 720, height: 482))
        try await split.pair()
        let reader = try fixture.open("Ask About Selection…")
        let draft = try #require(reader.sharing)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        editor.insertText("Why?", replacementRange: editor.selectedRange())
        try #require(draft.disclosure.scroll.isHidden)
        let stale = try split.review()
        try #require(reader.status.stringValue == "Ready to insert. No text sent.")
        try split.control("Exact prompt").performClick(nil)
        try checkInspection(in: split, draft: draft, reader: reader)
        stale.performClick(nil)
        await drainTerminalCallbacks()
        try checkInspection(in: split, draft: draft, reader: reader)
        let fresh = try split.review()
        try #require(fresh !== stale)
        try split.checkUndisclosed()
    }

    private func checkInspection(
        in split: SharingSplit, draft: TerminalSelectionSharing, reader: TerminalReading
    ) throws {
        let panel = try #require(reader.sidebar?.panel)
        let text = try #require(draft.disclosure.scroll.documentView as? NSTextView)
        try #require(panel.expanded && !text.isHiddenOrHasHiddenAncestor)
        try #require(
            text.visibleRect.height > 0 && text.string.utf8.elementsEqual(draft.prompt.utf8))
        try #require(split.window.firstResponder === reader.textView)
        try #require(alertButton("Insert Draft", in: panel) == nil && panel.approval == nil)
        try #require(reader.status.stringValue == "Review again before inserting.")
        try #require(try split.control("Review Draft").isEnabled)
        try split.checkUndisclosed()
    }

    @Test
    func pairedResizeNeverLeavesTypingInAHiddenTerminal() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        let window = split.window
        window.setContentSize(NSSize(width: 980, height: 772))
        try await split.pair()
        let draft = try split.ask()
        let panel = try #require(window.sharingSidebar?.panel)
        let agent = split.recipient.terminal
        try #require(!agent.isHidden && panel.expanded)
        try #require(window.makeFirstResponder(agent))
        window.setContentSize(NSSize(width: 720, height: 380))
        window.contentView?.layoutSubtreeIfNeeded()
        try #require(!agent.isHidden && window.firstResponder === agent)
        try #require(!panel.expanded)
        try checkCompactFocus(in: split, draft: draft, panel: panel)
        try split.checkUndisclosed()
        try fixture.app.type("x", keyCode: UInt16(kVK_ANSI_X), in: agent)
        try await verifyPastedBytes(Data([120]), at: split.bytes)
    }

    private func checkCompactFocus(
        in split: SharingSplit, draft: TerminalSelectionSharing, panel: TerminalDraftPanel
    ) throws {
        let app = split.fixture.app
        let agent = split.recipient.terminal
        try app.press(
            "a", keyCode: UInt16(kVK_ANSI_A), in: split.window, modifiers: [.option, .command])
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        try #require(split.window.firstResponder === editor && panel.expanded && agent.isHidden)
        editor.insertText("Edited", replacementRange: editor.selectedRange())
        try #require(draft.question.stringValue.contains("Edited"))
        try app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: editor)
        #expect(!panel.expanded && !agent.isHidden)
        #expect(split.window.firstResponder === agent)
        #expect(split.human.process.sendCount == 1)
    }

    @Test
    func reviewRevokesOnSheetAndAfterReturningToTheQuestion() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        try await split.pair()
        let draft = try split.ask()
        let old = try split.review()
        let sheet = NSWindow()
        split.window.beginSheet(sheet, completionHandler: nil)
        try #require(split.window.attachedSheet === sheet)
        old.performClick(nil)
        try split.checkUndisclosed()
        split.window.endSheet(sheet)
        try await waitFor("the sheet to detach") { split.window.attachedSheet == nil }
        try #require(split.window.makeFirstResponder(split.recipient.view))
        old.performClick(nil)
        try split.checkUndisclosed()
        try split.control("Show Evidence").performClick(nil)
        try checkRetiredAction(in: split, draft: draft)
    }

    private func checkRetiredAction(in split: SharingSplit, draft: TerminalSelectionSharing) throws
    {
        let stale = try split.review()
        try split.control("Show Evidence").performClick(nil)
        draft.question.selectText(nil)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        editor.insertText("New question", replacementRange: editor.selectedRange())
        let fresh = try split.review()
        try #require(stale !== fresh)
        stale.performClick(nil)
        try split.checkUndisclosed()
        try #require(split.window.sharingSidebar?.panel?.approval != nil)
        split.controller.focusOtherPane()
        split.controller.focusOtherPane()
        fresh.performClick(nil)
        try split.checkUndisclosed()
        #expect(split.recipient.process.sendCount == 0)
    }
}
