// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [SplitDirection.right, .below])
    func keyboardReviewMovesThroughTheNativeButtonWithoutSendingReturn(direction: SplitDirection)
        async throws
    {
        let split = try makeSharingSplit(direction: direction)
        try await activateTestWindow(split.window)
        try await split.begin(paired: true)
        let (_, draft) = try split.fixture.openQuestion()
        let editor = try draft.editQuestion("Why?")
        try split.checkKeyboardCancellation(draft: draft, editor: editor)
        let insert = try focusReviewThenConfirm(in: split, draft: draft)
        await drainTerminalCallbacks()
        try split.checkUndisclosed()
        try #require(insert.accessibilityPerformPress())
        try #require(split.window.firstResponder === split.destination)
        try await split.expectInput(bracketed(draft.prompt))
        try #require(split.recipientWrites == 1)
        try split.sendReturn()
        try await split.expectInput()
        #expect(
            split.clipboardUnchanged && split.human.process.sendCount == 1)
    }

    private func focusReviewThenConfirm(in split: SharingSplit, draft: TerminalSelectionSharing)
        throws -> NSButton
    {
        let editor = try draft.editQuestion()
        try split.app.type(.tab, in: editor)
        let review = try split.control("Review Draft")
        try #require(split.window.firstResponder === review)
        try #require(review.accessibilityPerformPress())
        let insert = try split.control("Insert Draft")
        try #require(split.window.firstResponder === insert)
        try holdSpaceAcrossReview(on: insert, app: split.app)
        try split.checkUndisclosed()
        try #require(split.panel?.insertButton === insert)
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
        let split = try await pairedSplit()
        let draft = try split.ask()
        let first = draft.prompt
        try split.review().performClick(nil)
        try split.click("Show Draft")
        draft.question.selectText(nil)
        let editor = try draft.editQuestion("Current")
        var current: NSView = editor
        for label in ["Review Draft", "Copy for Agent", "Exact prompt", "Last paste"] {
            try split.app.type(.tab, in: current)
            let button = try split.control(label)
            try #require(split.window.firstResponder === button, "Expected \(label)")
            current = button
        }
        let history = try split.control("Last paste")
        try #require(history.accessibilityPerformPress())
        let text = try draft.promptView()
        try #require(text.string == first && draft.disclosure.showingQueued)
        #expect(
            split.recipientWrites == 1
                && split.clipboardUnchanged)
    }

    @Test
    func unpairedTabFindsCopyAndLiveKeysStillReachTheTerminal() async throws {
        let split = try makeSharingSplit()
        try await split.begin()
        let (_, draft) = try split.fixture.openQuestion()
        let editor = try draft.editQuestion("Why?")
        try split.app.type(.enter, in: editor)
        try split.checkUndisclosed()
        try split.tabToCopyAndBack(draft)
        let pane = split.destination
        try #require(split.window.makeFirstResponder(pane))
        try split.app.type(.tab, in: pane)
        try split.app.type(" ", keyCode: UInt16(kVK_Space), in: pane)
        try await split.expectInput("\t ")
        #expect(split.window.firstResponder === pane && draft.lastQueued == nil)
        #expect(
            split.clipboardUnchanged && split.human.process.sendCount == 1)
    }

    enum CheckExit { case preview, done, disclosure, cancel }

    @Test(arguments: [[CheckExit.preview], [.done, .disclosure, .cancel]])
    func queuedPasteSurvivesEveryCheckExit(_ exits: [CheckExit]) async throws {
        let split = try await pairedSplit()
        let draft = try split.ask()
        try split.review().performClick(nil)
        try await split.expectInput(bracketed(draft.prompt))
        let panel = try #require(split.panel)
        for exit in exits {
            try #require(try split.control("Last paste").accessibilityPerformPress())
            if exit != .preview {
                try #require(panel.mode == .checking && draft.question.isHiddenOrHasHiddenAncestor)
            }
            try split.finishCheck(exit, draft, panel: panel)
            try #require(panel.mode == .collapsed)
            try #require(
                split.panel?.mode == .collapsed && split.window.firstResponder === split.destination
            )
            try await split.expectInput()
            try #require(split.recipientWrites == 1)
        }
        #expect(split.clipboardUnchanged)
    }
}

extension SharingSplit {
    fileprivate func checkKeyboardCancellation(draft: TerminalSelectionSharing, editor: NSTextView)
        throws
    {
        try app.type(.enter, in: editor)
        let insert = try control("Insert Draft")
        try #require(window.firstResponder === insert)
        try #require(!destination.isHiddenOrHasHiddenAncestor)
        try checkUndisclosed()
        try app.type(.enter, in: insert)
        try #require(window.firstResponder === insert)
        try app.type(.escape, in: insert)
        try #require(draft.question.currentEditor() === window.firstResponder)
        try #require(draft.question.stringValue == "Why?")
        try #require(panel?.approval == nil)
        try #require(!insert.accessibilityPerformPress())
        try reject(insert)
    }

    fileprivate func tabToCopyAndBack(_ draft: TerminalSelectionSharing) throws {
        let editor = try draft.editQuestion()
        try app.type(.tab, in: editor)
        let copy = try control("Copy for Agent")
        try #require(window.firstResponder === copy)
        try app.type("\t", keyCode: UInt16(kVK_Tab), in: copy, modifiers: .shift)
        try #require(window.firstResponder === draft.question.currentEditor())
        #expect(draft.question.stringValue == "Why?")
        try checkUndisclosed()
    }

    fileprivate func finishCheck(
        _ route: TerminalWindowTests.CheckExit, _ draft: TerminalSelectionSharing,
        panel: TerminalDraftPanel
    ) throws {
        switch route {
        case .preview:
            let text = try draft.promptView()
            try #require(text.string == draft.prompt && !text.isHiddenOrHasHiddenAncestor)
            try #require(window.makeFirstResponder(text))
            text.selectAll(nil)
            try #require(text.accessibilitySelectedText() == draft.prompt)
            try app.type(.escape, in: text)
        case .done:
            try #require(try control("Done").accessibilityPerformPress())
        case .disclosure:
            let excerpt = try #require(panel.sidebar.current?.textView)
            try app.type(.tab, in: excerpt)
            let disclosure = try control("Prompt")
            try #require(disclosure.accessibilityLabel() == "Exact prompt")
            try #require(window.firstResponder === disclosure)
            try app.type(.escape, in: disclosure)
        case .cancel:
            try #require(panel.tryToPerform(#selector(NSResponder.cancelOperation(_:)), with: nil))
        }
    }
}
