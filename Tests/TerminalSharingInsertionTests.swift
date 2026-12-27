// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func sharingMenuRequiresBothAnOpenDraftAndACompatibleRecipient() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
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
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let plan = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let fixture = SelectionFixture(plan: plan)
        defer { fixture.close() }
        let session = try await fixture.ready("input-ready")
        let before = fixture.board.changeCount
        let first = try fixture.open("Ask About Selection…")
        let sharing = try #require(first.sharing)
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
        try appendingMarker(in: fixture, session: session)
        let expected = Data("\u{1b}[200~\(sharing.prompt)\u{1b}[201~x".utf8)
        try await verifyPastedBytes(expected, at: home.appending(path: "bytes"))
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

    @Test
    func sharingStaleMenuCannotInsertAfterClosureOrLostFocus() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let plan = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let fixture = SelectionFixture(plan: plan)
        defer { fixture.close() }
        let session = try await fixture.ready("input-ready")
        let window = try #require(session.view.window)
        let reader = try fixture.shareAndResume()
        let item = try #require(try fixture.insertionMenu().items.first)
        try #require(item.isEnabled)
        try #require(window.makeFirstResponder(nil))
        try checkExpiredShare(item, in: fixture, session: session)
        try #require(window.makeFirstResponder(session.view))
        reader.close()
        try checkExpiredShare(item, in: fixture, session: session)
        try appendingMarker(in: fixture, session: session)
        try await verifyPastedBytes(Data("x".utf8), at: home.appending(path: "bytes"))
    }

    @Test
    func sharingFailedInsertionLeavesInputUntouchedAndExplainsRecovery() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let plan = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let fixture = SelectionFixture(plan: plan)
        defer { fixture.close() }
        let session = try await fixture.ready("input-ready")
        let window = try #require(session.view.window)
        let reader = try fixture.shareAndResume()
        let menu = try fixture.insertionMenu()
        try #require(menu.items.first?.isEnabled == true)
        session.dataReceived(slice: Array("\u{1b}[?2004l".utf8)[...])
        menu.performActionForItem(at: 0)
        #expect(session.process.sendCount == 0)
        try await dismissReadingWarning(window, message: "Couldn’t Insert Shared Selection")
        #expect(reader.textView.string == "input-ready")
        try appendingMarker(in: fixture, session: session)
        try await verifyPastedBytes(Data("x".utf8), at: home.appending(path: "bytes"))
    }

    private func checkExpiredShare(
        _ item: NSMenuItem, in fixture: SelectionFixture, session: PrismSession
    ) throws {
        #expect(!fixture.app.delegate.validateMenuItem(item))
        fixture.app.delegate.insertSharedSelection(item)
        try #require(session.process.sendCount == 0)
    }

    private func appendingMarker(in fixture: SelectionFixture, session: PrismSession) throws {
        try fixture.app.type("x", keyCode: 7, in: session.terminal)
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
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let plan = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let fixture = SelectionFixture(plan: plan)
        defer { fixture.close() }
        let agent = try await fixture.ready("input-ready")
        let controller = try #require(fixture.app.delegate.controllers.first)
        // Mount the sidebar before capturing the source. Its first appearance
        // can change the grid on small screens, retiring the old presentation.
        _ = try fixture.shareAndResume()
        let human = try await openHumanDraft(in: controller)
        let reader = try fixture.shareAndResume()
        let draft = try #require(reader.sharing)
        #expect(draft.excerpt.text == "cache miss")
        controller.focusOtherPane()
        try insertAfterChangingFocus(
            in: fixture, controller: controller, agent: agent, human: human)
        try appendingMarker(in: fixture, session: agent)
        let expected = Data("\u{1b}[200~\(draft.prompt)\u{1b}[201~x".utf8)
        try await verifyPastedBytes(expected, at: home.appending(path: "bytes"))
        let show = try #require(alertButton("Show in Terminal", in: reader.view))
        show.performClick(nil)
        try #require(controller.focusedCommandSession === human)
        try #require(human.send([10]))
        try await waitFor("the original human draft") {
            human.terminal.string.contains("draft intact")
        }
    }

    @Test
    func sharingAcrossPanesDoesNotRedirectInputAfterReflow() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let other = try await fixture.ready()
        let controller = try #require(fixture.app.delegate.controllers.first)
        let window = try #require(controller.window)
        window.setFrame(try #require(window.screen?.visibleFrame), display: true)
        let human = try await openHumanDraft(in: controller)
        let original = try #require(human.selectionEvidence())
        let reader = try fixture.shareAndResume()
        window.contentView?.layoutSubtreeIfNeeded()
        try #require(!original.isCurrent)
        controller.focusOtherPane()
        let show = try #require(alertButton("Show in Terminal", in: reader.view))
        show.performClick(nil)
        try #require(reader.status.stringValue == "Original unavailable. Showing saved text.")
        try #require(controller.focusedCommandSession === other)
        try #require(reader.textView.string == "cache miss")
        try fixture.app.type("x", keyCode: 7, in: other.terminal)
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
        try await waitFor("the human pane") { view.string.contains("private cache miss private") }
        try #require(session.send(Array("my draft".utf8)))
        view.setSelectedRange((view.string as NSString).range(of: "cache miss"))
        return session
    }

    private func insertAfterChangingFocus(
        in fixture: SelectionFixture, controller: TerminalWindowController, agent: PrismSession,
        human: PrismSession
    ) throws {
        let stale = try #require(try fixture.insertionMenu().items.first)
        try #require(stale.isEnabled)
        let sends = human.process.sendCount
        controller.focusOtherPane()
        try #require(controller.focusedCommandSession === human)
        try checkExpiredShare(stale, in: fixture, session: agent)
        #expect(human.process.sendCount == sends)
        controller.focusOtherPane()
        let fresh = try fixture.insertionMenu()
        fresh.performActionForItem(at: 0)
        try #require(agent.process.sendCount == 1)
        #expect(human.process.sendCount == sends)
    }
}
