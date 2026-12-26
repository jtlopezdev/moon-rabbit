// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func manualInsertionKeepsOnlyItsLastAcceptedVersion() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(
            plan: sharedForegroundReader(rawInputReader(in: home, bracketed: true)))
        defer { fixture.close() }
        let session = try await fixture.ready("input-ready")
        let reader = try fixture.shareAndResume()
        let draft = try #require(reader.sharing)
        let first = draft.prompt
        let before = fixture.board.changeCount
        let bytes = home.appending(path: "bytes")
        let menu = try fixture.insertionMenu()
        let old = try #require(menu.items.first)
        menu.performActionForItem(at: 0)
        try #require(old.representedObject == nil && !old.isEnabled)
        try #require(draft.lastQueued?.prompt == first)
        fixture.app.delegate.insertSharedSelection(old)
        let expected = "\u{1b}[200~\(first)\u{1b}[201~"
        try await verifyPastedBytes(Data(expected.utf8), at: bytes)
        try inspectPastPrompt(draft, fixture: fixture, session: session)
        #expect(session.process.sendCount == 1 && fixture.board.changeCount == before)
        try await queueNextPrompt(draft, fixture: fixture, bytes: bytes, starting: expected)
    }

    private func inspectPastPrompt(
        _ draft: TerminalSelectionSharing, fixture: SelectionFixture, session: PrismSession
    ) throws {
        let reader = try #require(draft.reader)
        draft.question.selectText(nil)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        editor.insertText("e\u{301}🐇", replacementRange: editor.selectedRange())
        try #require(reader.status.isHidden)
        let history = try #require(alertButton("Last queued", in: reader.view))
        try #require(!history.isHiddenOrHasHiddenAncestor)
        history.performClick(nil)
        let preview = try #require(draft.disclosure.scroll.documentView as? NSTextView)
        try #require(!preview.isHiddenOrHasHiddenAncestor)
        #expect(preview.string == draft.lastQueued?.prompt && preview.string != draft.prompt)
        #expect(preview.accessibilityLabel() == "Last queued prompt")
        #expect(alertButton("Copy Current", in: reader.view)?.keyEquivalent == "\r")
        try #require(reader.hostWindow?.makeFirstResponder(session.view) == true)
        let unavailable = try #require(try fixture.insertionMenu().items.first)
        #expect(!unavailable.isEnabled && unavailable.title.contains("Show current"))
        let current = try #require(alertButton("Show current", in: reader.view))
        current.performClick(nil)
        #expect(preview.string.utf8.elementsEqual(draft.prompt.utf8))
        #expect(preview.accessibilityLabel() == "Exact prompt for agent")
    }

    private func queueNextPrompt(
        _ draft: TerminalSelectionSharing, fixture: SelectionFixture, bytes: URL, starting: String
    ) async throws {
        let reader = try #require(draft.reader)
        let second = draft.prompt
        let menu = try fixture.insertionMenu()
        try #require(menu.items.first?.isEnabled == true)
        menu.performActionForItem(at: 0)
        #expect(draft.lastQueued?.prompt.utf8.elementsEqual(second.utf8) == true)
        let expected = starting + "\u{1b}[200~\(second)\u{1b}[201~"
        try await verifyPastedBytes(Data(expected.utf8), at: bytes)
        let button = try #require(alertButton("Last queued", in: reader.view))
        #expect(button.isHiddenOrHasHiddenAncestor)
        draft.question.selectText(nil)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        editor.insertText("Different", replacementRange: editor.selectedRange())
        button.performClick(nil)
        let text = try #require(draft.disclosure.scroll.documentView as? NSTextView)
        #expect(text.string.utf8.elementsEqual(second.utf8))
        editor.insertText("!", replacementRange: editor.selectedRange())
        #expect(!draft.disclosure.showingQueued && text.string == draft.prompt)
        reader.close()
        #expect(draft.lastQueued == nil && text.string.isEmpty)
        try await verifyPastedBytes(Data(expected.utf8), at: bytes)
    }

    @Test
    func manualDraftGeometryPreservesTheGridWithoutAnExtraHeading() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let window = try #require(session.view.window as? TerminalWindow)
        let original = window.frame
        let viewport = session.terminal.frame.size
        let revision = session.liveRevision
        let reader = try fixture.open("Ask About Selection…")
        window.contentView?.layoutSubtreeIfNeeded()
        try #require(window.sharingSidebar?.current === reader)
        #expect(window.frame.height == original.height)
        #expect(!textValues(in: reader.view).contains("Agent"))
        if window.frame.width == original.width + SharingWindowGeometry.width {
            #expect(session.terminal.frame.size == viewport)
            #expect(session.liveRevision == revision)
        }
        reader.close()
        #expect(window.frame == original && session.process.sendCount == 0)
    }
}
