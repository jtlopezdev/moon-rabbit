// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func aQueuedKeyCannotReachTheFixtureBeforeChoiceOrReturn() async throws {
        let home = try temporaryHome()
        let fixture = SelectionFixture(
            plan: try SharingSplit.shell(in: home), expectedQueuedKeys: 2
        ).scoped()
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        let pane = split.destination
        try await expectOutput("input-ready", in: pane.string)
        let event = try split.app.keyEvent(
            "q", keyCode: UInt16(kVK_ANSI_Q), in: split.window, modifiers: [])
        try #require(split.window.firstResponder === pane)
        NSApp.postEvent(event, atStart: true)
        try await waitFor("the first queued key") { split.fixture.keyboard.rejected == 1 }
        try split.checkUndisclosed()
        try await split.pair()
        let draft = try split.ask()
        let insert = try split.review()
        try #require(insert.accessibilityPerformPress())
        let expected = Data("\u{1b}[200~\(draft.prompt)\u{1b}[201~".utf8)
        try #require(split.window.firstResponder === pane)
        NSApp.postEvent(event, atStart: true)
        try await waitFor("the queued key after Insert") { split.fixture.keyboard.rejected == 2 }
        try await split.verifyReviewedPaste(expected, writes: 1)
        try split.app.type(.q, in: pane)
        try await verifyPastedBytes(expected + Data([113]), at: split.bytes)
    }

    @Test(arguments: [false, true])
    func recipientCompositionExpiresApprovalEvenAfterCancel(cancel: Bool) async throws {
        let split = try await pairedSplit()
        let draft = try split.ask()
        let confirm = try split.review()
        let client = try #require(split.destination.inputContext?.client)
        client.setMarkedText(
            "ni", selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0))
        try #require(client.hasMarkedText() && split.recipient.prepareSharedInsertion() == nil)
        if cancel { client.unmarkText() }
        try split.perform(.click(confirm), .expect(.undisclosed))
        #expect(client.hasMarkedText() == !cancel)
        #expect(draft.lastQueued == nil)
        client.unmarkText()
        try split.perform(.click(confirm), .expect(.undisclosed))
        try #require(split.recipient.send([120]))
        try await verifyPastedBytes(Data([120]), at: split.bytes)
    }

    @Test
    func markedQuestionCannotStartReviewOrCopy() async throws {
        let split = try await pairedSplit()
        let (reader, draft) = try split.fixture.openQuestion()
        let editor = try draft.editQuestion()
        try checkMarkedQuestion(draft, editor: editor)
        let marked = editor.markedRange()
        try selectTheme(.jupiterClover, in: themeMenu(in: split.app))
        try #require(editor.markedRange() == marked && editor.string == "ni")
        try split.perform(
            .control("Copy for Agent"), .control("Review Draft"), .expect(.undisclosed))
        #expect(editor.hasMarkedText() && split.window.firstResponder === editor)
        #expect(reader.sidebar?.panel?.approval == nil)
        editor.unmarkText()
        await drainTerminalCallbacks()
        try split.checkUndisclosed()
    }

    @Test
    func choosingAPaneDoesNotCommitMarkedQuestionText() async throws {
        let split = try makeSharingSplit()
        try await split.begin()
        try split.checkUndisclosed()
        let (reader, draft) = try split.fixture.openQuestion()
        let editor = try draft.editQuestion()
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
        let split = try await pairedSplit()
        let draft = try split.ask()
        let old = try split.review()
        try split.app.type(.x, .x, in: split.destination)
        try await verifyPastedBytes(Data("xx".utf8), at: split.bytes)
        old.performClick(nil)
        #expect(draft.lastQueued == nil && split.recipientWrites == 2)
        try await verifyPastedBytes(Data("xx".utf8), at: split.bytes)
        let paste = "\u{1b}[200~\(draft.prompt)\u{1b}[201~"
        for count in 1...2 {
            try split.perform(.control("Show Draft"))
            let fresh = try split.review()
            fresh.performClick(nil)
            fresh.performClick(nil)
            let expected = "xx" + String(repeating: paste, count: count)
            try await verifyPastedBytes(Data(expected.utf8), at: split.bytes)
        }
        #expect(split.clipboardUnchanged)
    }

    @Test
    func leavingAndReturningToTheNativeTabRetiresApproval() async throws {
        let split = try makeSharingSplit()
        let tab = try await openProgramBadgeTestTab(from: split.window, in: split.app)
        let other = try #require(tab.window)
        try await expectOutput("live> ", in: tab.prism.string)
        try await split.app.selectOtherNativeTab(split.window)
        try await split.pair()
        let draft = try split.ask()
        let stale = try split.review()
        try await split.app.selectOtherNativeTab(other)
        try #require(draft.reader?.sidebar?.panel?.approval == nil)
        try await split.app.selectOtherNativeTab(split.window)
        try #require(split.window.makeFirstResponder(split.destination))
        try split.perform(.click(stale), .expect(.undisclosed))
        await drainTerminalCallbacks()
        try split.checkUndisclosed()
    }
}
