// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func sharingMenuRequiresBothAnOpenDraftAndACompatibleRecipient() async throws {
        let (fixture, session) = try await SelectionFixture().select()
        let menu = try fixture.insertionMenu()
        #expect(menu.items.map(\.title) == ["Share a selection first"])
        let reader = try fixture.shareAndResume()
        let unavailable = try fixture.insertionMenu()
        #expect(unavailable.items.first?.isEnabled == false)
        #expect(unavailable.items.first?.title.contains("bracketed paste") == true)
        #expect(session.process.sendCount == 0)
        reader.close()
        #expect(try fixture.insertionMenu().items.map(\.title) == ["Share a selection first"])
    }

    @Test
    func sharingInsertsTheRequestedDraftWithoutUsingTheClipboard() async throws {
        let (fixture, session, bytes) = try await manualDraftTarget()
        let before = fixture.board.changeCount
        let (first, sharing) = try fixture.openQuestion()
        sharing.question.stringValue = "Is it ready?"
        try #require(first.hostWindow?.makeFirstResponder(session.view) == true)
        let second = try fixture.shareAndResume()
        let menu = try fixture.insertionMenu()
        try checkDraftChoices(menu, first: sharing, second: second)
        try #require(session.process.sendCount == 0)
        menu.performActionForItem(at: 1)
        try #require(session.process.sendCount == 1)
        #expect(sharing.lastQueued?.prompt == sharing.prompt)
        #expect(first.status.stringValue == "Paste queued. Check the receiving pane.")
        try fixture.app.type(.x, in: session.terminal)
        let expected = Data("\u{1b}[200~\(sharing.prompt)\u{1b}[201~x".utf8)
        try await verifyPastedBytes(expected, at: bytes)
        #expect(fixture.board.changeCount == before)
        #expect(fixture.activity.runtime.events.isEmpty)
    }

    private func checkDraftChoices(
        _ menu: NSMenu, first: TerminalSelectionSharing, second: TerminalReading
    ) throws {
        let labels = [second.sharing?.menuLabel, first.menuLabel].compactMap { $0 }
        #expect(labels.last?.contains("Is it ready?") == true)
        try #require(menu.items.map(\.title) == labels)
        try #require(menu.items.allSatisfy { $0.isEnabled })
        #expect(second.sharing?.choices.itemTitles == Array(labels.reversed()))
    }

    enum InsertionFailure: CaseIterable { case focusThenClose, unbracketed, editedThenUndone }

    @Test(arguments: InsertionFailure.allCases)
    func staleInsertionProtectsTheReceivingPrompt(_ failure: InsertionFailure) async throws {
        let (fixture, session, bytes) = try await manualDraftTarget()
        let window = try #require(session.view.window)
        let reader = try fixture.shareAndResume()
        let menu = try fixture.insertionMenu()
        let item = try #require(menu.items.first)
        try #require(item.isEnabled)
        if failure == .unbracketed {
            session.receiveFrames("\u{1b}[?2004l")
            menu.performActionForItem(at: 0)
            #expect(session.process.sendCount == 0)
            try await dismissReadingWarning(window, message: "Couldn’t Insert Shared Selection")
            #expect(reader.textView.string == "input-ready")
        } else if failure == .focusThenClose {
            try #require(window.makeFirstResponder(nil))
            try fixture.checkExpiredShare(item, session: session)
            try #require(window.makeFirstResponder(session.view))
            reader.close()
            try fixture.checkExpiredShare(item, session: session)
        } else {
            try fixture.verifyUndoneEdit(reader, session, item)
            #expect(try Data(contentsOf: bytes).isEmpty)
            return
        }
        try fixture.app.type(.x, in: session.terminal)
        try await verifyPastedBytes(Data("x".utf8), at: bytes)
    }

    func manualDraftTarget(sourceLocation: SourceLocation = #_sourceLocation) async throws
        -> (SelectionFixture, PrismSession, URL)
    {
        let home = try temporaryHome()
        let plan = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let fixture = SelectionFixture(plan: plan).scoped(sourceLocation: sourceLocation)
        return (fixture, try await fixture.ready("input-ready"), home.appending(path: "bytes"))
    }
}

extension SelectionFixture {
    func insertionMenu() throws -> NSMenu {
        let menu = try #require(edit.item(withTitle: "Insert Shared Selection")?.submenu)
        try #require(menu.delegate?.menuNeedsUpdate?(menu) != nil)
        menu.update()
        return menu
    }
}

extension TerminalWindowTests {
    @Test
    func sharingAcrossPanesKeepsTheHumanDraftIntact() async throws {
        let (fixture, agent, bytes) = try await manualDraftTarget()
        let controller = try #require(fixture.app.delegate.controllers.first)
        // Mount the sidebar before capturing the source. Its first appearance
        // can change the grid on small screens, retiring the old presentation.
        _ = try fixture.shareAndResume()
        let human = try await openHumanDraft(in: controller)
        let reader = try fixture.shareAndResume()
        let draft = try #require(reader.sharing)
        #expect(draft.excerpt.text == "cache miss")
        controller.focusOtherPane()
        try fixture.insertAfterChangingFocus(
            controller: controller, agent: agent, human: human)
        try fixture.app.type(.x, in: agent.terminal)
        let expected = Data("\u{1b}[200~\(draft.prompt)\u{1b}[201~x".utf8)
        try await verifyPastedBytes(expected, at: bytes)
        try reader.click("Show in Terminal")
        try #require(controller.focusedCommandSession === human)
        try #require(human.send([10]))
        try await expectOutput("draft intact", in: human.terminal.string)
    }

    @Test
    func sharingAcrossPanesDoesNotRedirectInputAfterReflow() async throws {
        let (fixture, other) = try await SelectionFixture().select()
        let (controller, window) = try fixture.app.firstWindow()
        window.setFrame(try #require(window.screen?.visibleFrame), display: true)
        let human = try await openHumanDraft(in: controller)
        let original = try #require(human.selectionEvidence())
        let reader = try fixture.shareAndResume()
        window.contentView?.layoutSubtreeIfNeeded()
        try #require(!original.isCurrent)
        controller.focusOtherPane()
        try reader.click("Show in Terminal")
        try #require(reader.status.stringValue == "Original unavailable. Showing saved text.")
        try #require(controller.focusedCommandSession === other)
        try #require(reader.textView.string == "cache miss")
        try fixture.app.type(.x, in: other.terminal)
        #expect(other.process.sendCount == 1 && human.process.sendCount == 1)
    }

    private func openHumanDraft(in controller: TerminalWindowController) async throws
        -> PrismSession
    {
        let plan = shellFixture(
            #"""
            /bin/stty raw -echo || exit 1
            printf 'private cache miss private'
            IFS= read -r line && [ "$line" = 'my draft' ] || exit 2
            printf '\r\ndraft intact'
            IFS= read -r finish
            """#)
        controller.split(.right, plan: plan, make: startupSession)
        let session = try #require(controller.focusedCommandSession as? PrismSession)
        let view = session.terminal
        try await expectOutput("private cache miss private", in: view.string)
        try #require(session.send(Array("my draft".utf8)))
        view.selectOccurrence("cache miss")
        return session
    }
}

extension SelectionFixture {
    fileprivate func verifyUndoneEdit(
        _ reading: TerminalReading, _ session: PrismSession, _ item: NSMenuItem
    ) throws {
        let draft = try #require(reading.sharing)
        let original = draft.snapshot
        draft.question.selectText(nil)
        try draft.editQuestion("X").deleteBackward(nil)
        try #require(draft.question.stringValue.isEmpty && !draft.matches(original))
        try #require(session.terminal.window?.makeFirstResponder(session.terminal) == true)
        #expect(!app.delegate.validateMenuItem(item))
        app.delegate.insertSharedSelection(item)
        #expect(session.process.sendCount == 0)
    }

    fileprivate func checkExpiredShare(_ item: NSMenuItem, session: PrismSession) throws {
        #expect(!app.delegate.validateMenuItem(item))
        app.delegate.insertSharedSelection(item)
        try #require(session.process.sendCount == 0)
    }

    fileprivate func insertAfterChangingFocus(
        controller: TerminalWindowController, agent: PrismSession, human: PrismSession
    ) throws {
        let stale = try #require(try insertionMenu().items.first)
        try #require(stale.isEnabled)
        let sends = human.process.sendCount
        controller.focusOtherPane()
        try #require(controller.focusedCommandSession === human)
        try checkExpiredShare(stale, session: agent)
        #expect(human.process.sendCount == sends)
        controller.focusOtherPane()
        try insertionMenu().performActionForItem(at: 0)
        try #require(agent.process.sendCount == 1)
        #expect(human.process.sendCount == sends)
    }
}
