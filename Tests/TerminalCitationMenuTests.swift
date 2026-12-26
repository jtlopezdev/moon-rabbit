// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func selectionMenuChecksTheSameAddressWhenOnlyTheSpinnerChanged() async throws {
        try await withCheckedMenu { menu, reader, session in
            let view = session.terminal
            let offer = try #require(menu.item(withTitle: "Reveal Evidence"))
            let ask = try #require(menu.item(withTitle: "Ask About Selection…"))
            let share = try #require(menu.item(withTitle: "Share Selection…"))
            try #require(offer.isEnabled && ask.isEnabled && share.isEnabled)
            try await session.presentUpdate("\rWorking 2")
            try #require(view.accessibilitySelectedText()?.hasSuffix(":2") == true)
            menu.update()
            #expect(!ask.isEnabled && !share.isEnabled)
            try #require(offer.isEnabled)
            menu.performActionForItem(at: menu.index(of: offer))
            #expect(view.window?.firstResponder === reader.textView)
            #expect(reader.textView.accessibilitySelectedText() == "retry later")
        }
    }

    @Test(arguments: [false, true])
    func returningToAnAddressCannotRestoreAnOldMenuOffer(changeFocus: Bool) async throws {
        try await withCheckedMenu { menu, reader, session in
            let view = session.terminal
            let offer = try #require(menu.item(withTitle: "Reveal Evidence"))
            try interruptSelection(in: view, changeFocus: changeFocus)
            menu.update()
            #expect(!offer.isEnabled)
            let action = try #require(offer.action)
            try #require(NSApp.sendAction(action, to: offer.target, from: offer))
            try #require(!reader.hasTextSelection && view.window?.firstResponder === view)
            let button = try #require((view.window as? TerminalWindow)?.titlebar.ask)
            try #require(button.title == "Show line 2" && button.accessibilityPerformPress())
            #expect(reader.textView.accessibilitySelectedText() == "retry later")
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

    @Test(arguments: [false, true])
    func aMenuUpdateDuringAPendingFrameIsPassive(replaced: Bool) async throws {
        try await withCheckedMenu { menu, reader, session in
            let view = session.terminal
            let offer = try #require(menu.item(withTitle: "Reveal Evidence"))
            let address = try #require(reader.sharing?.excerpt.id)
            let update = replaced ? "\u{1b}[H\(address):1" : "\rWorking 2"
            let shown = view.displayedRevision
            session.dataReceived(slice: Array(update.utf8)[...])
            menu.update()
            try #require(!offer.isEnabled && view.displayedRevision == shown)
            let action = try #require(offer.action)
            try #require(NSApp.sendAction(action, to: offer.target, from: offer))
            try #require((view.window?.firstResponder === view) == replaced)
            #expect(reader.textView.accessibilitySelectedText() == (replaced ? "" : "retry later"))
        }
    }

    private func withCheckedMenu(
        _ check: @MainActor (NSMenu, TerminalReading, PrismSession) async throws -> Void
    ) async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        let view = session.terminal
        let token = "\(id):2"
        try await session.presentUpdate("\u{1b}[2J\u{1b}[H\(token)\r\nWorking 1")
        view.setSelectedRange((view.string as NSString).range(of: token))
        let menu = try selectionContextMenu(view)
        menu.update()
        let changes = fixture.board.changeCount
        try await check(menu, reader, session)
        await drainTerminalCallbacks()
        #expect(fixture.app.delegate.readers.drafts == [reader])
        #expect(session.process.sendCount == 0 && fixture.board.changeCount == changes)
    }
}
