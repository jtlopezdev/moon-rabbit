// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

enum SharingChange: CaseIterable {
    case replacement, focus, closedDraft, history, unbracketed, busy

    @MainActor
    func apply(to split: SharingSplit, reader: TerminalReading) async throws {
        let agent = split.recipient
        switch self {
        case .replacement:
            let original = try #require(agent.process.foregroundJob())
            try Data().write(to: split.home.appending(path: "advance"))
            try await expectOutput("input-ready", in: agent.terminal.string)
            try #require(agent.process.foregroundJob() == original)
        case .focus: split.controller.focusOtherPane()
        case .closedDraft: reader.close()
        case .history, .unbracketed: try changeDisplay(agent)
        case .busy: try #require(agent.writer.admit([97]))
        }
    }

    @MainActor
    private func changeDisplay(_ agent: PrismSession) throws {
        if self == .history {
            let rows = String(repeating: "output\r\n", count: agent.terminal.rows + 1)
            agent.receiveFrames(rows)
            agent.scroll(by: 1)
            try #require(agent.isScrolledBack)
        } else {
            agent.receiveFrames("\u{1b}[?2004l")
            try #require(!agent.bracketedPaste)
        }
    }

    @MainActor
    func restore(_ split: SharingSplit) throws {
        let agent = split.recipient
        try #require(split.window.makeFirstResponder(agent.view))
        agent.scroll(by: .min)
        agent.receiveFrames("\u{1b}[?2004h")
        try #require(agent.bracketedPaste && !agent.isScrolledBack)
    }
}

extension TerminalWindowTests {
    enum DraftRoute: String, CaseIterable {
        case menu = "Share Selection…"
        case review = "Ask About Selection…"
    }

    @Test(arguments: DraftRoute.allCases, SharingChange.allCases)
    func insertionRechecksTheLiveJob(_ route: DraftRoute, _ change: SharingChange) async throws {
        let split = try makeSharingSplit(replacing: change == .replacement)
        let ready = change == .replacement ? "first-ready" : "input-ready"
        if route == .review {
            try await split.pair(ready: ready)
        } else {
            try await split.begin(ready: ready)
        }
        let reader = try split.fixture.open(route.rawValue)
        let menu = route == .menu ? try split.activeInsertionMenu() : nil
        let sends = split.human.process.sendCount
        let confirm = route == .review ? try split.review() : nil
        try await change.apply(to: split, reader: reader)
        try split.checkUndisclosed()
        if let menu {
            menu.performActionForItem(at: 0)
        } else {
            try #require(confirm).performClick(nil)
        }
        try split.checkUndisclosed()
        try #require(split.human.process.sendCount == sends)
        if route == .review { try split.checkRejectedReview(change, reader: reader) }
        try await split.checkAfterRecovery(change)
        #expect(split.human.process.sendCount == sends)
    }
}

extension SharingSplit {
    fileprivate func activeInsertionMenu() throws -> NSMenu {
        try #require(window.makeFirstResponder(recipient.view))
        let menu = try fixture.insertionMenu()
        try #require(menu.items.first?.isEnabled == true)
        return menu
    }
}

extension TerminalWindowTests {
    @Test
    func sharingDraftOutlivesItsSourceWithoutAnOffscreenWindow() async throws {
        let fixture = SelectionFixture().scoped()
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
        let (fixture, session) = try await SelectionFixture().select()
        let window = try #require(session.view.window as? TerminalWindow)
        let readers = fixture.app.delegate.readers
        let first = try fixture.shareAndResume()
        let (second, draft) = try fixture.openQuestion()
        let editor = try draft.editQuestion("Draft 🐇")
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

    @Test(arguments: [SplitDirection.right, .below])
    func sharingBetweenLiveJobsRequiresOneExplicitPaste(direction: SplitDirection) async throws {
        let split = try makeSharingSplit(
            direction: direction, reader: { SharingSplit.reader(in: $0) })
        try await split.begin()
        let sends = split.human.process.sendCount
        let draft = try split.ask()
        let expected = try checkPreview(draft)
        try split.checkUndisclosed()
        try #require(split.human.process.sendCount == sends)
        try #require(try Data(contentsOf: split.input) == Data(SharingSplit.command.utf8))
        try await split.complete()
        try #require(try checkPreview(draft).utf8.elementsEqual(expected.utf8))
        try await split.insertReviewedPrompt(expected)
    }

    private func checkPreview(_ draft: TerminalSelectionSharing) throws -> String {
        let preview = try draft.promptView()
        let excerpt = SharedExcerpt(id: draft.excerpt.id, text: SharingSplit.selected)
        let expected = excerpt.prompt(question: "Why?")
        try #require(preview.string.utf8.elementsEqual(expected.utf8))
        try #require(draft.prompt.utf8.elementsEqual(expected.utf8))
        return expected
    }
}

extension SharingSplit {
    fileprivate func checkAfterRecovery(_ change: SharingChange) async throws {
        if window.attachedSheet != nil {
            try await dismissReadingWarning(
                window, message: "Couldn’t Insert Shared Selection")
        }
        if change == .busy {
            // The next decoder event can pump the pending writer, so account for
            // the previously admitted byte separately from the rejected paste.
            recipient.writer.drain()
            try await verifyPastedBytes(Data("a".utf8), at: bytes)
        }
        try change.restore(self)
        await drainTerminalCallbacks()
        let prior = change == .busy ? "a" : ""
        try #require(recipientWrites == prior.utf8.count)
        try #require(try Data(contentsOf: bytes) == Data(prior.utf8))
        try #require(clipboardUnchanged)
        // A sentinel after recovery makes a delayed write or a queued retry observable.
        try #require(recipient.send([120]))
        let expected = Data((prior + "x").utf8)
        try await verifyPastedBytes(expected, at: bytes)
        #expect(try Data(contentsOf: input) == Data(SharingSplit.command.utf8))
        #expect(clipboardUnchanged)
    }

    fileprivate func checkRejectedReview(_ change: SharingChange, reader: TerminalReading) throws {
        #expect(panel?.approval == nil)
        #expect(reader.sharing?.lastQueued == nil)
        #expect(window.attachedSheet == nil)
        let expected: DraftInsertionIssue
        switch change {
        case .replacement:
            expected = .disconnected
            #expect(controller.draftPairing?.recipient == nil)
        case .history: expected = .history
        case .unbracketed: expected = .unbracketed
        case .busy: expected = .busy
        case .focus, .closedDraft: return
        }
        #expect(reader.status.stringValue == expected.message)
    }

    fileprivate func insertReviewedPrompt(_ prompt: String) async throws {
        let humanSends = human.process.sendCount
        try PaneClickFixture.click(recipient.view, padding: true)
        try #require(controller.focusedCommandSession === recipient)
        let menu = try fixture.insertionMenu()
        try #require(menu.items.first?.isEnabled == true)
        try checkUndisclosed()
        menu.performActionForItem(at: 0)
        try #require(recipientWrites == 1)
        try #require(human.process.sendCount == humanSends)
        let expected = Data("\u{1b}[200~\(prompt)\u{1b}[201~".utf8)
        try await verifyPastedBytes(expected, at: bytes)
        #expect(recipientWrites == 1)
        #expect(human.process.sendCount == humanSends)
        #expect(try Data(contentsOf: input) == Data((SharingSplit.command + "xx\r").utf8))
        #expect(clipboardUnchanged)
        #expect(fixture.activity.runtime.events.isEmpty)
    }
}
