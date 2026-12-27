// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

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
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let title = "Use This Pane for Drafts"
        #expect(try fixture.windowMenu().item(withTitle: title)?.isEnabled == false)
        let job = sharedForegroundReader(SharingSplit.reader(in: home))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        let pairing = try #require(split.controller.draftPairing)
        try await waitFor("the live right job") {
            split.recipient.terminal.string.contains("input-ready")
        }
        try #require(pairing.recipient == nil)
        let stale = try selectionContextMenu(split.recipient.terminal, at: 0)
        let item = try #require(stale.item(withTitle: title))
        split.controller.focusOtherPane()
        try #require(try fixture.windowMenu().item(withTitle: title)?.isEnabled == false)
        stale.performActionForItem(at: stale.index(of: item))
        #expect(pairing.recipient == nil)
        split.controller.focusOtherPane()
        try fixture.chooseRecipient()
        try #require(pairing.recipient?.pane?.session === split.recipient)
        try checkDisconnect(in: split, stale: stale, item: item)
    }

    private func checkDisconnect(in split: SharingSplit, stale: NSMenu, item: NSMenuItem) throws {
        let menu = try split.fixture.windowMenu()
        let title = "Use This Pane for Drafts"
        #expect(menu.item(withTitle: title)?.state == .on)
        let disconnect = try #require(menu.item(withTitle: "Disconnect Drafts"))
        try #require(disconnect.isEnabled && !disconnect.isHidden)
        menu.performActionForItem(at: menu.index(of: disconnect))
        stale.performActionForItem(at: stale.index(of: item))
        #expect(split.controller.draftPairing?.recipient == nil)
        let view = split.recipient.terminal
        let context = try selectionContextMenu(view, at: 0)
        let pick = try #require(context.item(withTitle: title))
        context.performActionForItem(at: context.index(of: pick))
        #expect(split.controller.draftPairing?.recipient?.position == "Right pane")
        let paired = try selectionContextMenu(view, at: 0)
        let clear = try #require(paired.item(withTitle: "Disconnect Drafts"))
        paired.performActionForItem(at: paired.index(of: clear))
        #expect(split.controller.draftPairing?.recipient == nil)
        try split.checkUndisclosed()
        #expect(split.human.process.sendCount == 0 && split.window.sharingSidebar == nil)
    }

    @Test
    func draftMenuRequiresTheSameForegroundImageAtDispatch() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true), replacing: true)
        let split = try SharingSplit(fixture, home: home, direction: .below, job: job)
        try await waitFor("the first job") {
            split.recipient.terminal.string.contains("first-ready")
        }
        let menu = try fixture.windowMenu()
        let item = try #require(menu.item(withTitle: "Use This Pane for Drafts"))
        try #require(item.isEnabled)
        let original = try #require(split.recipient.process.foregroundJob())
        try Data().write(to: home.appending(path: "advance"))
        try await waitFor("replacement") { split.recipient.terminal.string.contains("input-ready") }
        try #require(split.recipient.process.foregroundJob() == original)
        menu.performActionForItem(at: menu.index(of: item))
        #expect(split.controller.draftPairing?.recipient == nil)
        try fixture.chooseRecipient()
        #expect(split.controller.draftPairing?.recipient?.position == "Bottom pane")
        try split.checkUndisclosed()
        split.window.close()
        #expect(split.controller.draftPairing == nil)
    }
}
