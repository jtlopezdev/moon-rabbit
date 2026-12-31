// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func eachUploadNeedsItsOwnReviewAndCheckReturnsToThePendingQuestion() async throws {
        let split = try makeSharingSplit(shell: uploadShell)
        let first = try await split.beginUploads()
        var bytes = Data()
        try await split.submitUpload(first, bytes: &bytes)
        try split.perform(.control("Last paste"))
        try first.verifyVisiblePrompt()
        try split.perform(.control("Done"))
        let other = try await split.successfulUpload()
        try await split.checkFirstReply(first, pending: other)
        try await verifyPastedBytes(bytes, at: split.bytes)
        try await split.typeMissingFact(bytes: &bytes)
        try split.perform(.control("Show Draft"))
        try #require(other.reader?.sidebar?.current?.sharing === other && other.lastQueued == nil)
        try await split.submitUpload(other, bytes: &bytes)
        try await split.checkSecondReply(other)
        try await verifyPastedBytes(bytes, at: split.bytes)
        try await split.finishUploadCommand()
    }

    @Test
    func manualInsertionKeepsOnlyItsLastAcceptedVersion() async throws {
        let (fixture, session, bytes) = try await manualDraftTarget()
        let reader = try fixture.shareAndResume()
        let draft = try #require(reader.sharing)
        let first = draft.prompt
        let before = fixture.board.changeCount
        let menu = try fixture.insertionMenu()
        let old = try #require(menu.items.first)
        menu.performActionForItem(at: 0)
        try #require(old.representedObject == nil && !old.isEnabled)
        try #require(draft.lastQueued?.prompt == first)
        fixture.app.delegate.insertSharedSelection(old)
        let expected = "\u{1b}[200~\(first)\u{1b}[201~"
        try await verifyPastedBytes(Data(expected.utf8), at: bytes)
        try fixture.inspectPastPrompt(draft, session: session)
        #expect(session.process.sendCount == 1 && fixture.board.changeCount == before)
        try await fixture.queueNextPrompt(draft, bytes: bytes, starting: expected)
    }

    @Test
    func manualDraftGeometryPreservesTheGridWithoutAnExtraHeading() async throws {
        let (fixture, session) = try await SelectionFixture().select()
        let window = try #require(session.view.window as? TerminalWindow)
        let original = window.frame
        let viewport = session.terminal.frame.size
        let revision = session.liveRevision
        let reader = try fixture.open("Ask About Selection…")
        window.contentView?.layoutSubtreeIfNeeded()
        try #require(window.sharingSidebar?.current === reader)
        #expect(window.frame.height == original.height)
        #expect(!textValues(in: reader.view).contains("Agent"))
        if window.frame.width == original.width + SharingWindowGeometry.width {
            #expect(session.terminal.frame.size == viewport)
            #expect(session.liveRevision == revision)
        }
        reader.close()
        #expect(window.frame == original && session.process.sendCount == 0)
    }
}

extension SharingSplit {
    func submitUpload(_ draft: TerminalSelectionSharing, bytes: inout Data) async throws {
        let pane = destination
        try perform(.control("Exact prompt"))
        try draft.verifyVisiblePrompt()
        let preview = draft.prompt
        let before = recipientWrites
        let button = try review()
        try #require(try Data(contentsOf: self.bytes) == bytes)
        try #require(recipientWrites == before)
        try #require(button.accessibilityPerformPress())
        bytes.append(contentsOf: "\u{1b}[200~\(preview)\u{1b}[201~".utf8)
        try #require(draft.lastQueued?.prompt.utf8.elementsEqual(preview.utf8) == true)
        try #require(!button.accessibilityPerformPress())
        try await verifyReviewedPaste(bytes, writes: before + 1)
        try perform(.expect(.focused(pane)), .type(.enter, in: pane))
        bytes.append(13)
        try await verifyPastedBytes(bytes, at: self.bytes)
    }

    fileprivate func checkFirstReply(
        _ draft: TerminalSelectionSharing, pending: TerminalSelectionSharing
    ) async throws {
        let pane = destination
        let editor = try #require(pending.question.currentEditor())
        let token = "(\(draft.excerpt.id):1–2)."
        let reply = "\u{1b}[2J\u{1b}[HRequested 30 seconds \(token)\r\nHow long did it wait?"
        try await recipient.presentUpdate(reply)
        try perform(.expect(.focused(editor)), .control("Show Terminal"))
        pane.selectOccurrence(token)
        try app.pressSelectionButton("Show lines 1–2", in: window)
        let reader = try #require(draft.reader)
        try #require(reader.textView.accessibilitySelectedText() == draft.excerpt.text)
        try #require(draft.excerpt.text.utf16.count == 57)
        try inspectCompactPrompt(draft, stage: "first")
        try app.type(.escape, in: reader.textView)
        try #require(window.firstResponder === pane && pending.lastQueued == nil)
        try #require(reader.sidebar?.current?.sharing === pending)
        try #require(reader.sidebar?.panel?.approval == nil)
    }

    fileprivate func inspectCompactPrompt(_ draft: TerminalSelectionSharing, stage: String) throws {
        let reader = try #require(draft.reader)
        let button = try control("Prompt")
        try #require(button.accessibilityLabel() == "Exact prompt")
        try #require(
            button.image == nil && button.visibleRect.width >= button.intrinsicContentSize.width)
        try #require(reader.status.visibleRect.width >= reader.status.intrinsicContentSize.width)
        try #require(button.accessibilityPerformPress())
        try draft.verifyVisiblePrompt()
        try #require(button.accessibilityPerformPress())
        try #require(button.image == nil && button.title == "Prompt")
        try #require(draft.disclosure.scroll.isHidden)
        try #require(window.firstResponder === reader.textView)
        try #require(destination.rows == 24)
        try captureReview(window, name: stage + "-return")
    }

    fileprivate func typeMissingFact(bytes: inout Data) async throws {
        let pane = destination
        try app.type("\u{f702}", keyCode: UInt16(kVK_LeftArrow), in: pane, modifiers: .shift)
        bytes.append(contentsOf: "\u{1b}[1;2D".utf8)
        try await verifyPastedBytes(bytes, at: self.bytes)
        pane.sendText("12 seconds")
        bytes.append(contentsOf: "12 seconds".utf8)
        try await verifyPastedBytes(bytes, at: self.bytes)
        try app.type(.enter, in: pane)
        bytes.append(13)
        try await verifyPastedBytes(bytes, at: self.bytes)
    }

    fileprivate func checkSecondReply(_ draft: TerminalSelectionSharing) async throws {
        let view = destination
        let token = "[\(draft.excerpt.id):1–2]"
        try await recipient.presentUpdate("\u{1b}[2J\u{1b}[HUpload succeeded \(token)")
        view.selectOccurrence(token)
        let shortcut = try app.keyEvent(
            "R", keyCode: UInt16(kVK_ANSI_R), in: window, modifiers: [.command, .shift])
        recipient.receiveFrames("\r\nWorking")
        try #require(view.displayedRevision != recipient.liveRevision)
        try #require(
            app.application.mainMenu?.performKeyEquivalent(with: shortcut) == true)
        let reader = try #require(draft.reader)
        try #require(draft.excerpt.text.utf16.count == 51)
        try #require(reader.textView.accessibilitySelectedText() == draft.excerpt.text)
        try #require(reader.status.stringValue == "Lines 1–2")
        try inspectCompactPrompt(draft, stage: "second")
        try #require(try control("Done").accessibilityPerformPress())
        try #require(window.firstResponder === view)
    }

    func finishUploadCommand() async throws {
        try #require(window.makeFirstResponder(source))
        source.sendText("xx\r")
        try await expectOutput("\npending-xx", in: source.string)
        #expect(clipboardUnchanged)
    }
}

extension TerminalSelectionSharing {
    func verifyVisiblePrompt() throws {
        let text = try promptView()
        try #require(!text.isHiddenOrHasHiddenAncestor)
        try #require(text.string.utf8.elementsEqual(prompt.utf8))
        try #require(!text.string.contains("private") && !text.string.contains("echo pending"))
    }
}

extension SelectionFixture {
    fileprivate func inspectPastPrompt(_ draft: TerminalSelectionSharing, session: PrismSession)
        throws
    {
        let reader = try #require(draft.reader)
        draft.question.selectText(nil)
        try draft.editQuestion("e\u{301}🐇")
        try #require(reader.status.isHidden)
        let history = try #require(alertButton("Last paste", in: reader.view))
        try #require(!history.isHiddenOrHasHiddenAncestor)
        history.performClick(nil)
        let preview = try draft.promptView()
        try #require(!preview.isHiddenOrHasHiddenAncestor)
        #expect(preview.string == draft.lastQueued?.prompt && preview.string != draft.prompt)
        #expect(preview.accessibilityLabel() == "Last pasted prompt")
        #expect(alertButton("Copy Current", in: reader.view)?.keyEquivalent == "\r")
        try #require(reader.hostWindow?.makeFirstResponder(session.view) == true)
        let unavailable = try #require(try insertionMenu().items.first)
        #expect(!unavailable.isEnabled && unavailable.title.contains("Show current"))
        try reader.click("Show current")
        #expect(preview.string.utf8.elementsEqual(draft.prompt.utf8))
        #expect(preview.accessibilityLabel() == "Exact prompt for agent")
    }

    fileprivate func queueNextPrompt(
        _ draft: TerminalSelectionSharing, bytes: URL, starting: String
    ) async throws {
        let reader = try #require(draft.reader)
        let second = draft.prompt
        let menu = try insertionMenu()
        try #require(menu.items.first?.isEnabled == true)
        menu.performActionForItem(at: 0)
        #expect(draft.lastQueued?.prompt.utf8.elementsEqual(second.utf8) == true)
        let expected = starting + "\u{1b}[200~\(second)\u{1b}[201~"
        try await verifyPastedBytes(Data(expected.utf8), at: bytes)
        let button = try #require(alertButton("Last paste", in: reader.view))
        #expect(button.isHiddenOrHasHiddenAncestor)
        draft.question.selectText(nil)
        let editor = try draft.editQuestion("Different")
        button.performClick(nil)
        let text = try draft.promptView()
        #expect(text.string.utf8.elementsEqual(second.utf8))
        editor.insertText("!", replacementRange: editor.selectedRange())
        #expect(!draft.disclosure.showingQueued && text.string == draft.prompt)
        reader.close()
        #expect(draft.lastQueued == nil && text.string.isEmpty)
        try await verifyPastedBytes(Data(expected.utf8), at: bytes)
    }
}
