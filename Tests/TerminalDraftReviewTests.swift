// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [SplitDirection.right, .below])
    func pairedReviewKeepsTheLiveGridAndInsertsOnlyOnce(direction: SplitDirection) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let split = try SharingSplit(
            fixture, home: home, direction: direction,
            job: sharedForegroundReader(SharingSplit.reader(in: home)))
        if direction == .right { split.window.setContentSize(NSSize(width: 1140, height: 780)) }
        split.window.contentView?.layoutSubtreeIfNeeded()
        try await split.pair()
        let frame = split.window.frame
        let humanGrid = split.human.machine.size
        let divider = split.window.splitDividerFraction
        let draft = try split.ask()
        try split.checkUndisclosed()
        try checkPairedLayout(in: split, compact: direction == .below)
        try await split.complete()
        try await pasteExactlyOnce(in: split, draft: draft)
        try checkReceipt(in: split, draft: draft)
        #expect(split.window.frame == frame && split.window.workspaceFrame == frame)
        #expect(
            split.window.splitDividerFraction == divider && split.window.splitDirection == direction
        )
        #expect(split.human.machine.size == humanGrid)
    }

    private func checkPairedLayout(in split: SharingSplit, compact: Bool) throws {
        let window = split.window
        window.contentView?.layoutSubtreeIfNeeded()
        let panel = try #require(window.sharingSidebar?.panel)
        try #require(panel.expanded && panel.superview === split.recipient.view.superview)
        try #require(window.firstResponder === split.human.view)
        try #require(try split.control("Copy for Agent").keyEquivalent == "\r")
        try #require(try split.destinationMenu().item(withTitle: "Disconnect")?.isEnabled == true)
        #expect(split.recipient.view.isHidden == compact)
        if !compact {
            #expect(!panel.frame.intersects(split.recipient.view.frame))
            #expect(split.recipient.terminal.rows > 4)
        }
    }

    private func pasteExactlyOnce(in split: SharingSplit, draft: TerminalSelectionSharing)
        async throws
    {
        let preview = try #require(draft.disclosure.scroll.documentView as? NSTextView)
        let value = SharedExcerpt(id: draft.excerpt.id, text: SharingSplit.selected)
        let prompt = value.prompt(question: "Why?")
        try #require(preview.string.utf8.elementsEqual(prompt.utf8))
        let humanSends = split.human.process.sendCount
        let insert = try split.review()
        try split.checkUndisclosed()
        let menu = try split.fixture.insertionMenu()
        try #require(menu.items.first?.title == "Review in the chosen pane")
        try #require(menu.items.first?.isEnabled == false)
        insert.performClick(nil)
        try #require(split.recipient.process.sendCount == 1)
        insert.performClick(nil)
        try #require(split.recipient.process.sendCount == 1)
        try #require(split.human.process.sendCount == humanSends)
        try await verifyPastedBytes(Data("\u{1b}[200~\(prompt)\u{1b}[201~".utf8), at: split.bytes)
        #expect(split.human.process.sendCount == humanSends)
        #expect(split.fixture.board.changeCount == split.changes)
        #expect(try Data(contentsOf: split.input) == Data((SharingSplit.command + "xx\r").utf8))
    }

    private func checkReceipt(in split: SharingSplit, draft: TerminalSelectionSharing) throws {
        let panel = try #require(split.window.sharingSidebar?.panel)
        try #require(!panel.expanded && panel.approval == nil)
        #expect(panel.frame.height == DraftPaneLayout.bar)
        #expect(split.window.firstResponder === split.recipient.terminal)
        #expect(textValues(in: panel).contains("Paste queued"))
        #expect(draft.lastQueued?.prompt == draft.prompt)
        #expect(draft.reader?.status.isHidden == true)
        #expect(draft.reader?.status.accessibilityLabel()?.contains("submit") == true)
        try inspectCompactReceipt(in: split, draft: draft)
        let show = try split.control("Show Draft")
        show.performClick(nil)
        try #require(panel.expanded && split.window.firstResponder === draft.reader?.textView)
        #expect(draft.reader?.textView.string == SharingSplit.selected)
        #expect(draft.question.stringValue == "Why?")
        try split.control("Show Terminal").performClick(nil)
        #expect(!panel.expanded && split.window.firstResponder === split.recipient.terminal)
        #expect(split.recipient.process.sendCount == 1 && !split.controller.needsInput)
    }

    private func inspectCompactReceipt(in split: SharingSplit, draft: TerminalSelectionSharing)
        throws
    {
        let panel = try #require(split.window.sharingSidebar?.panel)
        try split.control("Last paste").performClick(nil)
        let text = try #require(draft.disclosure.scroll.documentView as? NSTextView)
        try #require(panel.mode == .checking && !text.isHiddenOrHasHiddenAncestor)
        try #require(text.string.utf8.elementsEqual(draft.prompt.utf8))
        try #require(draft.reader?.status.stringValue == "Last paste")
        try #require(draft.reader?.status.accessibilityLabel() == "Last pasted prompt")
        try #require(text.accessibilityLabel() == "Last pasted prompt")
        try #require(draft.question.isHiddenOrHasHiddenAncestor)
        try split.control("Done").performClick(nil)
        try #require(!panel.expanded && split.window.firstResponder === split.recipient.terminal)
        #expect(split.recipient.process.sendCount == 1)
    }
}

extension TerminalWindowTests {
    @Test
    func aWrappedQuestionLeavesBothNumberedLinesVisibleInLastPaste() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try uploadShell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        let draft = try await beginUploads(in: split)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        editor.selectAll(nil)
        editor.insertText(
            "How long did the client actually wait before retrying?",
            replacementRange: editor.selectedRange())
        let prompt = draft.prompt
        try #require(prompt.utf8.count == 250 && !prompt.contains("private"))
        let bytes = Data("\u{1b}[200~\(prompt)\u{1b}[201~".utf8)
        let insert = try split.review()
        try split.checkUndisclosed()
        insert.performClick(nil)
        try await verifyPastedBytes(bytes, at: split.bytes)
        try inspectWrappedPrompt(draft, in: split)
        try await verifyPastedBytes(bytes, at: split.bytes)
    }

    private func inspectWrappedPrompt(_ draft: TerminalSelectionSharing, in split: SharingSplit)
        throws
    {
        try split.control("Last paste").performClick(nil)
        let window = split.window
        window.contentView?.layoutSubtreeIfNeeded()
        let text = try #require(draft.disclosure.scroll.documentView as? NSTextView)
        try #require(text.accessibilityLabel() == "Last pasted prompt")
        try #require(text.string.utf8.elementsEqual(draft.prompt.utf8))
        try #require(draft.disclosure.scroll.frame.height == 168)
        try #require(window.sharingSidebar?.panel?.frame.height == 272)
        try captureReview(window, name: "wrapped-question")
        for line in [
            "Question", "1 | upload stopped after 2 attempts", "2 | HTTP 429  Retry-After: 30",
        ] {
            let range = (text.string as NSString).range(of: line)
            try #require(range.location != NSNotFound)
            let rect = try text.fullGlyph(at: NSMaxRange(range) - 1)
            try #require(!rect.isEmpty)
            let visible = draft.disclosure.scroll.documentVisibleRect
            #expect(visible.contains(rect), "\(line) at \(rect) in \(visible)")
        }
        try split.control("Done").performClick(nil)
        #expect(window.firstResponder === split.recipient.terminal)
        #expect(split.recipient.process.sendCount == 1)
    }
}
