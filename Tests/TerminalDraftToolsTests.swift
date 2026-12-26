// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func pairedSelectionMenuUsesTheFrozenReadingAndKeepsShortcutsLocal() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(SharingSplit.reader(in: home))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        split.window.setContentSize(NSSize(width: 1060, height: 772))
        try await split.pair()
        let draft = try split.ask()
        let reader = try #require(draft.reader)
        try #require(draft.standaloneTools?.isHidden == true)
        try checkWrapping(in: split, reader: reader)
        try pressSelectionItem("Find text or a reference", in: split)
        try #require(!draft.search.isHidden && reader.searchField.currentEditor() != nil)
        try pressSelectionItem("Find text or a reference", in: split)
        try #require(draft.search.isHidden && split.window.firstResponder === reader.textView)
        try checkSelectionActions(in: split, draft: draft, reader: reader)
    }

    private func checkWrapping(in split: SharingSplit, reader: TerminalReading) throws {
        let shortcut = try split.fixture.app.keyEvent(
            "l", keyCode: UInt16(kVK_ANSI_L), in: split.window, modifiers: [.command, .option])
        let scroll = try #require(reader.textView.enclosingScrollView)
        try #require(!split.window.performKeyEquivalent(with: shortcut))
        try #require(!scroll.hasHorizontalScroller)
        try #require(split.window.makeFirstResponder(reader.textView))
        try pressSelectionItem("Wrap lines", in: split)
        try #require(scroll.hasHorizontalScroller)
        let menu = try split.menu(for: "2 selected lines")
        try #require(menu.item(withTitle: "Wrap lines")?.state == .off)
        try #require(split.window.performKeyEquivalent(with: shortcut))
        #expect(!scroll.hasHorizontalScroller && split.window.firstResponder === reader.textView)
    }

    private func checkSelectionActions(
        in split: SharingSplit, draft: TerminalSelectionSharing, reader: TerminalReading
    ) throws {
        try split.checkUndisclosed()
        reader.textView.setSelectedRange((reader.textView.string as NSString).range(of: "retry"))
        try pressSelectionItem("Copy Reference", in: split)
        let board = split.fixture.board
        try #require(board.string(forType: .string) == "\(draft.excerpt.id):2")
        let count = board.changeCount
        try pressSelectionItem("Show in Terminal", in: split)
        try #require(split.window.firstResponder === split.human.terminal)
        try #require(split.human.terminal.accessibilitySelectedText() == SharingSplit.selected)
        let menu = try split.menu(for: "2 selected lines")
        let stale = try #require(menu.item(withTitle: "Copy Reference"))
        try pressSelectionItem("Close Shared Selection", in: split)
        try #require(split.fixture.app.delegate.readers.drafts.isEmpty)
        menu.performActionForItem(at: menu.index(of: stale))
        #expect(board.changeCount == count && split.recipient.process.sendCount == 0)
    }

    private func pressSelectionItem(_ title: String, in split: SharingSplit) throws {
        let menu = try split.menu(for: "2 selected lines")
        let item = try #require(menu.item(withTitle: title))
        try #require(item.isEnabled)
        menu.performActionForItem(at: menu.index(of: item))
    }
}
