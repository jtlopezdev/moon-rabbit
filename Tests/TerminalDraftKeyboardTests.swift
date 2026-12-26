// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [SplitDirection.right, .below])
    func keyboardReviewMovesThroughTheNativeButtonWithoutSendingReturn(direction: SplitDirection)
        async throws
    {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: direction, job: job)
        try await activateTestWindow(split.window)
        try await split.pair()
        let reader = try fixture.open("Ask About Selection…")
        let draft = try #require(reader.sharing)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        editor.insertText("Why?", replacementRange: editor.selectedRange())
        try checkKeyboardCancellation(in: split, draft: draft, editor: editor)
        let insert = try focusReviewThenConfirm(in: split, draft: draft)
        await drainTerminalCallbacks()
        try split.checkUndisclosed()
        try #require(insert.accessibilityPerformPress())
        try #require(split.window.firstResponder === split.recipient.terminal)
        let paste = Data("\u{1b}[200~\(draft.prompt)\u{1b}[201~".utf8)
        try await verifyPastedBytes(paste, at: split.bytes)
        try #require(split.recipient.process.sendCount == 1)
        try fixture.app.type("\r", keyCode: 36, in: split.recipient.terminal)
        try await verifyPastedBytes(paste + Data([13]), at: split.bytes)
        #expect(fixture.board.changeCount == split.changes && split.human.process.sendCount == 1)
    }

    private func checkKeyboardCancellation(
        in split: SharingSplit, draft: TerminalSelectionSharing, editor: NSTextView
    ) throws {
        let app = split.fixture.app
        try app.type("\r", keyCode: UInt16(kVK_Return), in: editor)
        let insert = try split.control("Insert Draft")
        try #require(split.window.firstResponder === insert)
        try #require(!split.recipient.terminal.isHiddenOrHasHiddenAncestor)
        try split.checkUndisclosed()
        try app.type("\r", keyCode: UInt16(kVK_Return), in: insert)
        try #require(split.window.firstResponder === insert)
        try app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: insert)
        try #require(draft.question.currentEditor() === split.window.firstResponder)
        try #require(draft.question.stringValue == "Why?")
        try #require(split.window.sharingSidebar?.panel?.approval == nil)
        try #require(!insert.accessibilityPerformPress())
        insert.performClick(nil)
        try split.checkUndisclosed()
    }

    private func focusReviewThenConfirm(in split: SharingSplit, draft: TerminalSelectionSharing)
        throws -> NSButton
    {
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        try split.fixture.app.type("\t", keyCode: UInt16(kVK_Tab), in: editor)
        let review = try split.control("Review Draft")
        try #require(split.window.firstResponder === review)
        try #require(review.accessibilityPerformPress())
        let insert = try split.control("Insert Draft")
        try #require(split.window.firstResponder === insert)
        try holdSpaceAcrossReview(on: insert, app: split.fixture.app)
        try split.checkUndisclosed()
        try #require(split.window.sharingSidebar?.panel?.insertButton === insert)
        return insert
    }

    func holdSpaceAcrossReview(on insert: NSButton, app: AppFixture) throws {
        let window = try #require(insert.window)
        try #require(NSApp.isActive && window.isKeyWindow && window.firstResponder === insert)
        let key = UInt16(kVK_Space)
        let repeatDown = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: " ",
                charactersIgnoringModifiers: " ", isARepeat: true, keyCode: key))
        let up = try app.keyEvent(
            " ", keyCode: key, in: window, modifiers: [], eventType: .keyUp)
        app.application.postEvent(up, atStart: true)
        window.sendEvent(repeatDown)
        #expect(window.firstResponder === insert)
    }

    @Test
    func tabFromTheDraftReachesTheExactAndQueuedPrompts() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        try await split.pair()
        let draft = try split.ask()
        let first = draft.prompt
        try split.review().performClick(nil)
        try split.control("Show Draft").performClick(nil)
        draft.question.selectText(nil)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        editor.insertText("Current", replacementRange: editor.selectedRange())
        try tabThroughControls(in: split, startingAt: editor)
        let history = try split.control("Last paste")
        try #require(history.accessibilityPerformPress())
        let text = try #require(draft.disclosure.scroll.documentView as? NSTextView)
        try #require(text.string == first && draft.disclosure.showingQueued)
        #expect(
            split.recipient.process.sendCount == 1 && fixture.board.changeCount == split.changes)
    }

    private func tabThroughControls(in split: SharingSplit, startingAt editor: NSTextView) throws {
        let window = split.window
        var current: NSView = editor
        for label in ["Review Draft", "Copy for Agent", "Exact prompt", "Last paste"] {
            try split.fixture.app.type("\t", keyCode: UInt16(kVK_Tab), in: current)
            let button = try split.control(label)
            try #require(window.firstResponder === button, "Expected \(label)")
            current = button
        }
    }

    @Test
    func unpairedTabFindsCopyAndLiveKeysStillReachTheTerminal() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        try await split.begin()
        let reader = try fixture.open("Ask About Selection…")
        let draft = try #require(reader.sharing)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        editor.insertText("Why?", replacementRange: editor.selectedRange())
        try fixture.app.type("\r", keyCode: UInt16(kVK_Return), in: editor)
        try split.checkUndisclosed()
        try tabToCopyAndBack(draft, in: split)
        let pane = split.recipient.terminal
        try #require(split.window.makeFirstResponder(pane))
        try fixture.app.type("\t", keyCode: UInt16(kVK_Tab), in: pane)
        try fixture.app.type(" ", keyCode: UInt16(kVK_Space), in: pane)
        try await verifyPastedBytes(Data([9, 32]), at: split.bytes)
        #expect(split.window.firstResponder === pane && draft.lastQueued == nil)
        #expect(fixture.board.changeCount == split.changes && split.human.process.sendCount == 1)
    }

    private func tabToCopyAndBack(_ draft: TerminalSelectionSharing, in split: SharingSplit)
        throws
    {
        let app = split.fixture.app
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        try app.type("\t", keyCode: UInt16(kVK_Tab), in: editor)
        let copy = try split.control("Copy for Agent")
        try #require(split.window.firstResponder === copy)
        try app.type("\t", keyCode: UInt16(kVK_Tab), in: copy, modifiers: .shift)
        try #require(split.window.firstResponder === draft.question.currentEditor())
        #expect(draft.question.stringValue == "Why?")
        try split.checkUndisclosed()
    }

    @Test
    func inspectingTheQueuedTextWithTheKeyboardReturnsToTheCLI() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        try await split.pair()
        let draft = try split.ask()
        try split.review().performClick(nil)
        let paste = Data("\u{1b}[200~\(draft.prompt)\u{1b}[201~".utf8)
        try await verifyPastedBytes(paste, at: split.bytes)
        try #require(try split.control("Last paste").accessibilityPerformPress())
        let text = try #require(draft.disclosure.scroll.documentView as? NSTextView)
        try #require(text.string == draft.prompt && !text.isHiddenOrHasHiddenAncestor)
        try #require(split.window.makeFirstResponder(text))
        text.selectAll(nil)
        try #require(text.accessibilitySelectedText() == draft.prompt)
        try fixture.app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: text)
        try #require(split.window.firstResponder === split.recipient.terminal)
        try #require(split.window.sharingSidebar?.panel?.mode == .collapsed)
        try await verifyPastedBytes(paste, at: split.bytes)
        #expect(fixture.board.changeCount == split.changes)
    }

    @Test
    func leavingACompactCheckPreservesThePendingPaste() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        try await split.pair()
        let draft = try split.ask()
        try split.review().performClick(nil)
        let expected = Data("\u{1b}[200~\(draft.prompt)\u{1b}[201~".utf8)
        try await verifyPastedBytes(expected, at: split.bytes)
        let panel = try #require(split.window.sharingSidebar?.panel)
        for route in CheckExit.allCases {
            try #require(try split.control("Last paste").accessibilityPerformPress())
            try #require(panel.mode == .checking && draft.question.isHiddenOrHasHiddenAncestor)
            try finishCheck(via: route, in: split, panel: panel)
            try #require(
                panel.mode == .collapsed && split.window.firstResponder === split.recipient.terminal
            )
            try await verifyPastedBytes(expected, at: split.bytes)
            try #require(split.recipient.process.sendCount == 1)
        }
        #expect(fixture.board.changeCount == split.changes)
    }

    private enum CheckExit: CaseIterable { case done, disclosure, cancel }

    private func finishCheck(
        via route: CheckExit, in split: SharingSplit, panel: TerminalDraftPanel
    ) throws {
        let app = split.fixture.app
        switch route {
        case .done:
            try #require(try split.control("Done").accessibilityPerformPress())
        case .disclosure:
            let excerpt = try #require(panel.sidebar.current?.textView)
            try app.type("\t", keyCode: UInt16(kVK_Tab), in: excerpt)
            let disclosure = try split.control("Prompt")
            try #require(disclosure.accessibilityLabel() == "Exact prompt")
            try #require(split.window.firstResponder === disclosure)
            try app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: disclosure)
        case .cancel:
            try #require(panel.tryToPerform(#selector(NSResponder.cancelOperation(_:)), with: nil))
        }
    }
}
