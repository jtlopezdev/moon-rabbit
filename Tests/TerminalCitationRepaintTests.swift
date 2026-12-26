// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension PrismSession {
    // Deliver a complete update while a real child waits. Test both the
    // pending and painted states without making timing depend on a sleep.
    func presentUpdate(_ update: String) async throws {
        dataReceived(slice: Array(update.utf8)[...])
        try #require(liveRevision != terminal.displayedRevision)
        try await waitFor("presentation of a live display update") {
            self.liveRevision == self.terminal.displayedRevision
        }
    }
}

extension TerminalWindowTests {
    @Test
    func clientRangeSplitAfterAHyphenRequiresTheWholeExplicitSelection() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        let view = session.terminal
        let button = try #require((view.window as? TerminalWindow)?.titlebar.ask)
        let first = "\(id):1-"
        let whole = first + "\n  2"
        try await session.presentUpdate("\r\n\(first)\r\n  2\r\nWorking 45s")
        view.setSelectedRange((view.string as NSString).range(of: first))
        try #require(button.title == "Ask")
        view.setSelectedRange((view.string as NSString).range(of: whole))
        try #require(button.title == "Show lines 1–2")
        try await session.presentUpdate("\rWorking 46s")
        view.copy(nil)
        try #require(fixture.board.string(forType: .string) == whole)
        try #require(button.accessibilityPerformPress())
        #expect(reader.textView.accessibilitySelectedText() == reader.textView.string)
        #expect(reader.sharing?.reference.title == "\(id):1-2")
        #expect(session.process.sendCount == 0)
    }

    @Test
    func citationSurvivesCursorUpdatesButTheSourceLocationExpires() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        let token = "\(id):1-2"
        let view = session.terminal
        try await session.presentUpdate("\r\n\(token)\r\nWorking")
        view.setSelectedRange((view.string as NSString).range(of: token))
        let button = try #require((view.window as? TerminalWindow)?.titlebar.ask)
        try #require(button.title == "Show lines 1–2")
        let original = try #require(session.selectionEvidence())
        try await session.presentUpdate("\u{1b}[?25l")
        try #require(!original.isCurrent && !original.reveal())
        try #require(view.accessibilitySelectedText() == token)
        view.copy(nil)
        try #require(fixture.board.string(forType: .string) == token)
        try #require(button.accessibilityPerformPress())
        #expect(reader.status.stringValue == "Showing lines 1–2")
        #expect(view.window?.firstResponder === reader.textView)
        #expect(session.process.sendCount == 0)
    }

    @Test
    func aRepaintCannotSubstituteAnotherValidCitationOrReviveTheOldOne() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        let view = session.terminal
        let app = fixture.app.delegate
        try await session.presentUpdate("\r\n\(id):2")
        let range = (view.string as NSString).range(of: "\(id):2")
        view.setSelectedRange(range)
        let offer = try #require(TerminalCitation(in: app, view: view))
        try await session.presentUpdate("\r\(id):1")
        try #require(!offer.follow(in: app))
        try #require(!session.selectionIsActive && view.window?.firstResponder === view)
        let button = try #require((view.window as? TerminalWindow)?.titlebar.ask)
        try #require(button.isHidden && !button.accessibilityPerformPress())
        try await session.presentUpdate("\r\(id):2")
        view.setSelectedRange(range)
        try #require(!offer.follow(in: app))
        try #require(!reader.hasTextSelection && app.readers.drafts == [reader])
        try #require(button.accessibilityPerformPress())
        #expect(reader.textView.accessibilitySelectedText() == "retry later")
    }

    @Test
    func anOrdinarySelectionStillClearsOnLiveChanges() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let reader = try fixture.shareAndResume()
        let view = session.terminal
        let token = "MR12NOTHEX:2"
        try await session.presentUpdate("\r\n\(token)\r\nWorking 1s")
        view.setSelectedRange((view.string as NSString).range(of: token))
        let button = try #require((view.window as? TerminalWindow)?.titlebar.ask)
        try #require(button.title == "Ask")
        try await session.presentUpdate("\rWorking 2s")
        #expect(!session.selectionIsActive && button.isHidden)
        #expect(fixture.app.delegate.readers.drafts == [reader])
    }
}
