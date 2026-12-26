// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [SplitDirection.right, .below])
    func choosingAPaneFromAnUnpairedQuestionPreservesTheDraft(direction: SplitDirection)
        async throws
    {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: direction, job: job)
        try await split.begin()
        let frame = split.window.frame
        let draft = try split.ask()
        let prompt = draft.prompt
        try chooseFromDraft(in: split, draft: draft, direction: direction)
        try #require(split.controller.draftPairing?.recipient?.pane?.session === split.recipient)
        try #require(split.window.frame == frame)
        try #require(split.window.sharingSidebar?.panel != nil)
        try #require(split.window.sharingSidebar?.current?.sharing === draft)
        try #require(draft.prompt.utf8.elementsEqual(prompt.utf8) && draft.lastQueued == nil)
        try #require(try split.control("Review Draft").isEnabled)
        try #require(try split.control("Copy for Agent").isEnabled)
        try split.checkUndisclosed()
        try #require(split.human.process.sendCount == 1)
    }

    private func chooseFromDraft(
        in split: SharingSplit, draft: TerminalSelectionSharing, direction: SplitDirection
    ) throws {
        let sidebar = try #require(split.window.sharingSidebar)
        try #require(sidebar.panel == nil && sidebar.recipient == nil)
        try #require(!draft.splitTools.isHidden && draft.standaloneTools?.isHidden == true)
        try #require(try split.control("Copy for Agent").isEnabled)
        try #require(alertButton("Review Draft", in: sidebar) == nil)
        let choose = try split.control("Choose Pane")
        try #require(choose.accessibilityLabel() == "Draft destination")
        let menu = try split.menu(for: "Choose Pane")
        try #require(menu.item(withTitle: "Disconnect") == nil)
        let position = direction.panePositionLabel(isPrimary: false)
        let item = try #require(menu.item(withTitle: position))
        try #require(item.isEnabled)
        try split.checkUndisclosed()
        menu.performActionForItem(at: menu.index(of: item))
    }

    @Test
    func choosingFromASplitAppearsAndRetiresWithTheSecondPane() async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let reader = try fixture.shareAndResume()
        let draft = try #require(reader.sharing)
        let controller = try #require(
            session.view.window?.windowController as? TerminalWindowController)
        try #require(draft.splitTools.isHidden && draft.standaloneTools?.isHidden == false)
        let window = try #require(controller.terminalWindow)
        try fixture.app.press("d", keyCode: 2, in: window)
        let other = try #require(controller.activePane.session as? PrismSession)
        try await waitFor("a second pane") { other.terminal.string.contains("Café") }
        try #require(other !== session && draft.standaloneTools?.isHidden == true)
        try #require(
            !draft.splitTools.isHidden && alertButton("Choose Pane", in: reader.view) != nil)
        try fixture.app.press("w", keyCode: 13, in: window)
        try #require(controller.terminalPanes.count == 1)
        #expect(draft.splitTools.isHidden && draft.standaloneTools?.isHidden == false)
        #expect(reader.sharing === draft && session.process.sendCount == 0)
    }
}
