// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func aQueuedKeyCannotReachTheFixtureBeforeChoiceOrReturn() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(
            plan: try SharingSplit.shell(in: home), expectedQueuedKeys: 2)
        defer { fixture.close() }
        let split = try inputSplit(fixture, home: home)
        let pane = split.recipient.terminal
        try await waitFor("an isolated raw terminal") { pane.string.contains("input-ready") }
        let event = try fixture.app.keyEvent(
            "q", keyCode: UInt16(kVK_ANSI_Q), in: split.window, modifiers: [])
        try #require(split.window.firstResponder === pane)
        NSApp.postEvent(event, atStart: true)
        try await waitFor("the first queued key") { fixture.keyboard.rejected == 1 }
        try split.checkUndisclosed()
        try await split.pair()
        let draft = try split.ask()
        let insert = try split.review()
        try #require(insert.accessibilityPerformPress())
        let expected = Data("\u{1b}[200~\(draft.prompt)\u{1b}[201~".utf8)
        try #require(split.window.firstResponder === pane)
        NSApp.postEvent(event, atStart: true)
        try await waitFor("the queued key after Insert") { fixture.keyboard.rejected == 2 }
        try await verifyReviewedPaste(expected, in: split, writes: 1)
        try fixture.app.type("q", keyCode: UInt16(kVK_ANSI_Q), in: pane)
        try await verifyPastedBytes(expected + Data([113]), at: split.bytes)
    }

    @Test(arguments: [false, true])
    func recipientCompositionExpiresApprovalEvenAfterCancel(cancel: Bool) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let split = try inputSplit(fixture, home: home)
        try await split.pair()
        let draft = try split.ask()
        let confirm = try split.review()
        let client = try #require(split.recipient.terminal.inputContext?.client)
        client.setMarkedText(
            "ni", selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0))
        try #require(client.hasMarkedText() && split.recipient.prepareSharedInsertion() == nil)
        if cancel { client.unmarkText() }
        confirm.performClick(nil)
        try split.checkUndisclosed()
        #expect(client.hasMarkedText() == !cancel)
        #expect(draft.lastQueued == nil)
        client.unmarkText()
        confirm.performClick(nil)
        try split.checkUndisclosed()
        try #require(split.recipient.send([120]))
        try await verifyPastedBytes(Data([120]), at: split.bytes)
    }

    @Test
    func markedQuestionCannotStartReviewOrCopy() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let split = try inputSplit(fixture, home: home)
        try await split.pair()
        let reader = try fixture.open("Ask About Selection…")
        let draft = try #require(reader.sharing)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        try checkMarkedQuestion(draft, editor: editor)
        let marked = editor.markedRange()
        try selectTheme(.jupiterClover, in: themeMenu(in: fixture.app))
        try #require(editor.markedRange() == marked && editor.string == "ni")
        try split.control("Copy for Agent").performClick(nil)
        try split.control("Review Draft").performClick(nil)
        try split.checkUndisclosed()
        #expect(editor.hasMarkedText() && split.window.firstResponder === editor)
        #expect(reader.sidebar?.panel?.approval == nil)
        editor.unmarkText()
        await drainTerminalCallbacks()
        try split.checkUndisclosed()
    }

    @Test
    func choosingAPaneDoesNotCommitMarkedQuestionText() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let split = try inputSplit(fixture, home: home)
        try await split.begin()
        try split.checkUndisclosed()
        let reader = try fixture.open("Ask About Selection…")
        let draft = try #require(reader.sharing)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        try split.checkUndisclosed()
        let menu = try split.menu(for: "Choose Pane")
        let right = try #require(menu.item(withTitle: "Right pane"))
        try checkMarkedQuestion(draft, editor: editor)
        try split.checkUndisclosed()
        menu.performActionForItem(at: menu.index(of: right))
        try #require(editor.hasMarkedText() && split.window.firstResponder === editor)
        try #require(reader.sidebar?.recipient == nil && reader.sidebar?.panel == nil)
        try split.checkUndisclosed()
        editor.unmarkText()
        await drainTerminalCallbacks()
        try #require(reader.sidebar?.recipient == nil && draft.lastQueued == nil)
        try split.checkUndisclosed()
    }

    private func checkMarkedQuestion(_ draft: TerminalSelectionSharing, editor: NSTextView) throws {
        editor.setMarkedText(
            "ni", selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0))
        try #require(draft.isComposing)
        for command in [
            #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)),
        ] {
            #expect(!draft.control(draft.question, textView: editor, doCommandBy: command))
        }
    }

    @Test
    func editingTheReceivingPromptRequiresReviewAndPreservesEveryKey() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let split = try inputSplit(fixture, home: home)
        try await split.pair()
        let draft = try split.ask()
        let old = try split.review()
        for _ in 0..<2 { try fixture.app.type("x", keyCode: 7, in: split.recipient.terminal) }
        try await verifyPastedBytes(Data("xx".utf8), at: split.bytes)
        old.performClick(nil)
        #expect(draft.lastQueued == nil && split.recipient.process.sendCount == 2)
        try await verifyPastedBytes(Data("xx".utf8), at: split.bytes)
        let paste = "\u{1b}[200~\(draft.prompt)\u{1b}[201~"
        for count in 1...2 {
            try split.control("Show Draft").performClick(nil)
            let fresh = try split.review()
            fresh.performClick(nil)
            fresh.performClick(nil)
            let expected = "xx" + String(repeating: paste, count: count)
            try await verifyPastedBytes(Data(expected.utf8), at: split.bytes)
        }
        #expect(fixture.board.changeCount == split.changes)
    }

    private func inputSplit(_ fixture: SelectionFixture, home: URL) throws -> SharingSplit {
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        return try SharingSplit(fixture, home: home, direction: .right, job: job)
    }

    @Test
    func leavingAndReturningToTheNativeTabRetiresApproval() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let split = try inputSplit(fixture, home: home)
        let tab = try await openProgramBadgeTestTab(from: split.window, in: fixture.app)
        let other = try #require(tab.window)
        try await waitFor("the second shell") { tab.prism.string.contains("live> ") }
        try await fixture.app.selectOtherNativeTab(split.window)
        try await split.pair()
        let draft = try split.ask()
        let stale = try split.review()
        try await fixture.app.selectOtherNativeTab(other)
        try #require(draft.reader?.sidebar?.panel?.approval == nil)
        try await fixture.app.selectOtherNativeTab(split.window)
        try #require(split.window.makeFirstResponder(split.recipient.terminal))
        stale.performClick(nil)
        try split.checkUndisclosed()
        await drainTerminalCallbacks()
        try split.checkUndisclosed()
    }
}
