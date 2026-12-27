// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func sharingDraftOutlivesItsSourceWithoutAnOffscreenWindow() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let readers = fixture.app.delegate.readers
        weak var source: PrismSession?
        let reading: TerminalReading
        do {
            let session = try await fixture.ready()
            source = session
            reading = try fixture.open("Ask About Selection…")
            let host = try #require(session.view.window as? TerminalWindow)
            let sidebar = try #require(host.sharingSidebar)
            readers.present(reading, beside: host)
            try #require(readers.drafts == [reading] && readers.windows.isEmpty)
            try #require(reading.view.window === host)
            host.close()
            sidebar.detachAll()
            try #require(session.isClosed)
        }
        try await waitFor("the source session to be released") { source == nil }
        try checkSingleDetachedHost(for: reading, in: readers)
    }

    private func checkSingleDetachedHost(
        for reading: TerminalReading, in readers: TerminalReadingWindows
    )
        throws
    {
        readers.detach(reading, activate: false)
        let host = try #require(reading.hostWindow as? TerminalReadingWindow)
        try #require(readers.windows == [host] && readers.drafts == [reading])
        #expect(host.isVisible && !host.isRestorable && reading.textView.window === host)
        #expect(reading.textView.string == "Café 🐇\nretry later")
        host.performClose(nil)
        reading.close()
        readers.detach(reading, activate: false)
        #expect(readers.drafts.isEmpty && readers.windows.isEmpty)
        #expect(!host.isVisible)
    }

    @Test
    func sharingRetiresHiddenAndVisibleDraftsOnce() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let window = try #require(session.view.window as? TerminalWindow)
        let readers = fixture.app.delegate.readers
        let first = try fixture.shareAndResume()
        let second = try fixture.open("Ask About Selection…")
        let draft = try #require(second.sharing)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        editor.insertText("Draft 🐇", replacementRange: editor.selectedRange())
        first.close()
        first.close()
        #expect(readers.drafts == [second] && draft.choices.isHidden)
        #expect(
            draft.question.currentEditor() === editor && draft.question.stringValue == "Draft 🐇")
        readers.closeAll()
        readers.closeAll()
        readers.present(second, beside: window)
        let changes = fixture.board.changeCount
        draft.copyForAgent()
        draft.reference.performClick(nil)
        #expect(fixture.board.changeCount == changes)
        #expect(readers.drafts.isEmpty && readers.windows.isEmpty)
        #expect(window.sharingSidebar == nil && window.firstResponder === session.view)
        #expect(session.isRunning && second.view.window == nil)
    }
}
