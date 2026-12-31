// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox

@testable import MoonRabbit

extension SelectionFixture {
    func windowMenu() throws -> NSMenu {
        let menu = try #require(app.application.windowsMenu)
        try #require(menu.delegate?.menuNeedsUpdate?(menu) != nil)
        menu.update()
        return menu
    }

    func chooseRecipient() throws {
        let menu = try windowMenu()
        let choice = try #require(menu.item(withTitle: "Use This Pane for Drafts"))
        try #require(choice.isEnabled && choice.state == .off)
        menu.performActionForItem(at: menu.index(of: choice))
    }
}

extension TerminalWindowTests {
    @Test
    func draftMenuRequiresAnExplicitChoiceInTheFocusedSplit() async throws {
        let home = try temporaryHome()
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home)).scoped()
        let title = "Use This Pane for Drafts"
        #expect(try fixture.windowMenu().item(withTitle: title)?.isEnabled == false)
        let job = sharedForegroundReader(SharingSplit.reader(in: home))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        let pairing = try #require(split.controller.draftPairing)
        try await expectOutput("input-ready", in: split.destination.string)
        try #require(pairing.recipient == nil)
        let stale = try selectionContextMenu(split.destination, at: 0)
        let item = try #require(stale.item(withTitle: title))
        split.controller.focusOtherPane()
        try #require(try fixture.windowMenu().item(withTitle: title)?.isEnabled == false)
        stale.performActionForItem(at: stale.index(of: item))
        #expect(pairing.recipient == nil)
        split.controller.focusOtherPane()
        try fixture.chooseRecipient()
        try #require(pairing.recipient?.pane?.session === split.recipient)
        try split.checkDisconnect(stale: stale, item: item)
    }

    @Test
    func draftMenuRequiresTheSameForegroundImageAtDispatch() async throws {
        let split = try makeSharingSplit(direction: .below, replacing: true)
        try await expectOutput("first-ready", in: split.destination.string)
        let menu = try split.fixture.windowMenu()
        let item = try #require(menu.item(withTitle: "Use This Pane for Drafts"))
        try #require(item.isEnabled)
        let original = try #require(split.recipient.process.foregroundJob())
        try Data().write(to: split.home.appending(path: "advance"))
        try await expectOutput("input-ready", in: split.destination.string)
        try #require(split.recipient.process.foregroundJob() == original)
        menu.performActionForItem(at: menu.index(of: item))
        #expect(split.controller.draftPairing?.recipient == nil)
        try split.fixture.chooseRecipient()
        #expect(split.controller.draftPairing?.recipient?.position == "Bottom pane")
        try split.checkUndisclosed()
        split.window.close()
        #expect(split.controller.draftPairing == nil)
    }

    @Test
    func pairedSelectionMenuUsesTheFrozenReadingAndKeepsShortcutsLocal() async throws {
        let split = try makeSharingSplit(reader: { SharingSplit.reader(in: $0) })
        split.window.setContentSize(NSSize(width: 1060, height: 772))
        try await split.pair()
        let draft = try split.ask()
        let reader = try #require(draft.reader)
        try #require(draft.standaloneTools?.isHidden == true)
        try split.checkWrapping(reader: reader)
        try split.pressSelectionItem("Find text or a reference")
        try #require(!draft.search.isHidden && reader.searchField.currentEditor() != nil)
        try split.pressSelectionItem("Find text or a reference")
        try #require(draft.search.isHidden && split.window.firstResponder === reader.textView)
        try split.checkSelectionActions(draft: draft, reader: reader)
    }
}

extension SharingSplit {
    fileprivate func checkDisconnect(stale: NSMenu, item: NSMenuItem) throws {
        let menu = try fixture.windowMenu()
        let title = "Use This Pane for Drafts"
        #expect(menu.item(withTitle: title)?.state == .on)
        let disconnect = try #require(menu.item(withTitle: "Disconnect Drafts"))
        try #require(disconnect.isEnabled && !disconnect.isHidden)
        menu.performActionForItem(at: menu.index(of: disconnect))
        stale.performActionForItem(at: stale.index(of: item))
        #expect(controller.draftPairing?.recipient == nil)
        let view = destination
        try selectionContextMenu(view, at: 0).choose(title)
        #expect(controller.draftPairing?.recipient?.position == "Right pane")
        try selectionContextMenu(view, at: 0).choose("Disconnect Drafts")
        #expect(controller.draftPairing?.recipient == nil)
        try checkUndisclosed()
        #expect(human.process.sendCount == 0 && window.sharingSidebar == nil)
    }

    fileprivate func checkWrapping(reader: TerminalReading) throws {
        let shortcut = try app.keyEvent(
            "l", keyCode: UInt16(kVK_ANSI_L), in: window, modifiers: [.command, .option])
        let scroll = try #require(reader.textView.enclosingScrollView)
        try #require(!window.performKeyEquivalent(with: shortcut))
        try #require(!scroll.hasHorizontalScroller)
        try #require(window.makeFirstResponder(reader.textView))
        try pressSelectionItem("Wrap lines")
        try #require(scroll.hasHorizontalScroller)
        let menu = try self.menu(for: "2 lines")
        try #require(menu.item(withTitle: "Wrap lines")?.state == .off)
        try #require(window.performKeyEquivalent(with: shortcut))
        #expect(!scroll.hasHorizontalScroller && window.firstResponder === reader.textView)
    }

    fileprivate func checkSelectionActions(draft: TerminalSelectionSharing, reader: TerminalReading)
        throws
    {
        try checkUndisclosed()
        reader.textView.selectOccurrence("retry")
        try pressSelectionItem("Copy Reference")
        let board = fixture.board
        try #require(board.string(forType: .string) == "\(draft.excerpt.id):2")
        let count = board.changeCount
        try pressSelectionItem("Show in Terminal")
        try #require(window.firstResponder === source)
        try #require(source.accessibilitySelectedText() == SharingSplit.selected)
        let menu = try self.menu(for: "2 lines")
        let stale = try #require(menu.item(withTitle: "Copy Reference"))
        try pressSelectionItem("Close Shared Selection")
        try #require(app.delegate.readers.drafts.isEmpty)
        menu.performActionForItem(at: menu.index(of: stale))
        #expect(board.changeCount == count && recipientWrites == 0)
    }

    fileprivate func pressSelectionItem(_ title: String) throws {
        let menu = try self.menu(for: "2 lines")
        let item = try #require(menu.item(withTitle: title))
        try #require(item.isEnabled)
        menu.performActionForItem(at: menu.index(of: item))
    }
}
