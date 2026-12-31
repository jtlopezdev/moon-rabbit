// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    enum MenuChange: CaseIterable { case spinner, reselect, refocus, pending, replaced }

    @Test(arguments: MenuChange.allCases)
    func citationMenuRevalidatesItsOffer(_ change: MenuChange) async throws {
        let fixture = SelectionFixture().scoped()
        let session = try await fixture.ready()
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        let view = session.terminal
        let token = "\(id):2"
        try await session.presentUpdate("\u{1b}[2J\u{1b}[H\(token)\r\nWorking 1")
        view.selectOccurrence(token)
        let menu = try selectionContextMenu(view)
        menu.update()
        let changes = fixture.board.changeCount
        let offer = try #require(menu.item(withTitle: "Reveal Evidence"))
        if change == .spinner {
            try await refreshCitationMenu(menu, offer, session)
            #expect(view.window?.firstResponder === reader.textView)
        } else {
            try dispatchDisabledOffer(change, menu, offer, session, reader)
        }
        #expect(
            reader.textView.accessibilitySelectedText()
                == (change == .replaced ? "" : "retry later"))
        await drainTerminalCallbacks()
        #expect(fixture.app.delegate.readers.drafts == [reader])
        #expect(session.process.sendCount == 0 && fixture.board.changeCount == changes)
    }

    private func refreshCitationMenu(_ menu: NSMenu, _ offer: NSMenuItem, _ session: PrismSession)
        async throws
    {
        let ask = try #require(menu.item(withTitle: "Ask About Selection…"))
        let share = try #require(menu.item(withTitle: "Share Selection…"))
        try #require(offer.isEnabled && ask.isEnabled && share.isEnabled)
        try await session.presentUpdate("\rWorking 2")
        try #require(session.terminal.accessibilitySelectedText()?.hasSuffix(":2") == true)
        menu.update()
        #expect(!ask.isEnabled && !share.isEnabled)
        try #require(offer.isEnabled)
        menu.performActionForItem(at: menu.index(of: offer))
    }

    private func dispatchDisabledOffer(
        _ change: MenuChange, _ menu: NSMenu, _ offer: NSMenuItem, _ session: PrismSession,
        _ reader: TerminalReading
    ) throws {
        let view = session.terminal
        let pending = change == .pending || change == .replaced
        if pending {
            let address = try #require(reader.sharing?.excerpt.id)
            let update = change == .replaced ? "\u{1b}[H\(address):1" : "\rWorking 2"
            let shown = view.displayedRevision
            session.receiveFrames(update)
            menu.update()
            try #require(!offer.isEnabled && view.displayedRevision == shown)
        } else {
            try interruptSelection(in: view, changeFocus: change == .refocus)
            menu.update()
            #expect(!offer.isEnabled)
        }
        let action = try #require(offer.action)
        try #require(NSApp.sendAction(action, to: offer.target, from: offer))
        if pending {
            try #require((view.window?.firstResponder === view) == (change == .replaced))
        } else {
            try #require(!reader.hasTextSelection && view.window?.firstResponder === view)
            let button = try view.citationButton()
            try #require(button.title == "Show line 2" && button.accessibilityPerformPress())
        }
    }

    private func interruptSelection(in view: NSTextView, changeFocus: Bool) throws {
        let range = view.selectedRange()
        if changeFocus {
            let window = try #require(view.window)
            try #require(window.makeFirstResponder(nil) && window.firstResponder !== view)
            try #require(window.makeFirstResponder(view))
        } else {
            view.setSelectedRange(NSRange(location: 0, length: 0))
            view.setSelectedRange(range)
        }
        try #require(view.selectedRange() == range)
    }
}
