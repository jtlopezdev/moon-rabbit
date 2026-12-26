// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func pairingAnOpenDraftAndChangingPanesPreservesItsEditor() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let first = ShellLaunchPlan(
            executable: "/bin/sh",
            arguments: ["-c", #"printf '\033[?2004hsource'; IFS= read -r line"#],
            argumentZero: "sh", directory: home.path)
        let fixture = SelectionFixture(plan: sharedForegroundReader(first))
        defer { fixture.close() }
        let job = sharedForegroundReader(SharingSplit.reader(in: home))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        let pane = split.human.terminal
        try await waitFor("two jobs") {
            pane.string.contains("source")
                && split.recipient.terminal.string.contains("input-ready")
        }
        split.controller.focusOtherPane()
        pane.setSelectedRange(NSRange(location: 0, length: 6))
        let reader = try fixture.open("Ask About Selection…")
        let draft = try #require(reader.sharing)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        editor.insertText("Question", replacementRange: editor.selectedRange())
        try checkDestinationChange(in: split, reader: reader, draft: draft)
    }

    private func checkDestinationChange(
        in split: SharingSplit, reader: TerminalReading, draft: TerminalSelectionSharing
    ) throws {
        let host = split.window
        let frame = host.workspaceFrame
        split.controller.focusOtherPane()
        let menu = try split.fixture.insertionMenu()
        let old = try #require(menu.items.first)
        try #require(old.isEnabled)
        try split.fixture.chooseRecipient()
        try #require(host.frame == frame && reader.sidebar?.panel != nil)
        split.fixture.app.delegate.insertSharedSelection(old)
        try split.checkUndisclosed()
        try changeToLeft(in: split)
        try #require(reader.sidebar?.recipient?.pane?.session === split.human)
        try #require(reader.sidebar?.panel?.superview === split.human.view.superview)
        #expect(split.human.process.sendCount == 0)
        #expect(reader.sharing === draft && draft.question.stringValue == "Question")
        #expect(reader.textView.string == "source")
        try split.checkUndisclosed()
        let disconnect = try split.control("Disconnect")
        disconnect.performClick(nil)
        try #require(reader.sidebar?.recipient == nil)
        try #require(try split.control("Copy for Agent").isEnabled)
        try split.checkUndisclosed()
    }

    private func changeToLeft(in split: SharingSplit) throws {
        let panel = try #require(split.window.sharingSidebar?.panel)
        if !panel.expanded { try split.control("Show Evidence").performClick(nil) }
        let popUp = try #require(alertButton("Change", in: panel) as? NSPopUpButton)
        let menu = try #require(popUp.menu)
        try #require(menu.delegate?.menuNeedsUpdate?(menu) != nil)
        menu.update()
        try #require(menu.item(withTitle: "Right pane")?.state == .on)
        let left = try #require(menu.item(withTitle: "Left pane"))
        try #require(left.isEnabled)
        menu.performActionForItem(at: menu.index(of: left))
    }

    @Test
    func closingThePairedTabRetiresApprovalAndDetachesOnce() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(SharingSplit.reader(in: home))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        try await split.pair()
        let draft = try split.ask()
        let reader = try #require(draft.reader)
        let confirm = try split.review()
        split.window.close()
        confirm.performClick(nil)
        try split.checkUndisclosed()
        let host = try #require(reader.hostWindow as? TerminalReadingWindow)
        #expect(split.window.sharingSidebar == nil && split.controller.draftPairing == nil)
        #expect(fixture.app.delegate.readers.windows == [host])
        #expect(reader.view.window === host && reader.sidebar == nil)
        #expect(reader.sharing === draft && draft.question.stringValue == "Why?")
        #expect(!draft.disclosure.scroll.isHidden)
        #expect(alertButton("Review in Right Pane", in: reader.view) == nil)
        #expect(alertButton("Copy for Agent", in: reader.view) != nil)
        host.close()
        #expect(fixture.app.delegate.readers.drafts.isEmpty)
    }
}
