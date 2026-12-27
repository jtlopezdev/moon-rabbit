// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func eachUploadNeedsItsOwnReviewAndCheckReturnsToThePendingQuestion() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try uploadShell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        let first = try await beginUploads(in: split)
        var bytes = Data()
        try await submitUpload(first, in: split, bytes: &bytes)
        try split.control("Last paste").performClick(nil)
        try verifyVisiblePrompt(first)
        try split.control("Done").performClick(nil)
        let other = try await successfulUpload(in: split)
        try await checkFirstReply(first, pending: other, in: split)
        try await verifyPastedBytes(bytes, at: split.bytes)
        try await typeMissingFact(in: split, bytes: &bytes)
        try split.control("Show Draft").performClick(nil)
        try #require(other.reader?.sidebar?.current?.sharing === other && other.lastQueued == nil)
        try await submitUpload(other, in: split, bytes: &bytes)
        try await checkSecondReply(other, in: split)
        try await verifyPastedBytes(bytes, at: split.bytes)
        try await finishUploadCommand(in: split)
    }

    func submitUpload(
        _ draft: TerminalSelectionSharing, in split: SharingSplit, bytes: inout Data
    ) async throws {
        let pane = split.recipient.terminal
        try split.control("Exact prompt").performClick(nil)
        try verifyVisiblePrompt(draft)
        let preview = draft.prompt
        let before = split.recipient.process.sendCount
        let button = try split.review()
        try #require(try Data(contentsOf: split.bytes) == bytes)
        try #require(split.recipient.process.sendCount == before)
        try #require(button.accessibilityPerformPress())
        bytes.append(contentsOf: "\u{1b}[200~\(preview)\u{1b}[201~".utf8)
        try #require(draft.lastQueued?.prompt.utf8.elementsEqual(preview.utf8) == true)
        try #require(!button.accessibilityPerformPress())
        try await verifyReviewedPaste(bytes, in: split, writes: before + 1)
        try #require(split.window.firstResponder === pane)
        try split.fixture.app.type("\r", keyCode: UInt16(kVK_Return), in: pane)
        bytes.append(13)
        try await verifyPastedBytes(bytes, at: split.bytes)
    }

    func verifyVisiblePrompt(_ draft: TerminalSelectionSharing) throws {
        let text = try #require(draft.disclosure.scroll.documentView as? NSTextView)
        try #require(!text.isHiddenOrHasHiddenAncestor)
        try #require(text.string.utf8.elementsEqual(draft.prompt.utf8))
        try #require(!text.string.contains("private") && !text.string.contains("echo pending"))
    }

    private func checkFirstReply(
        _ draft: TerminalSelectionSharing, pending: TerminalSelectionSharing, in split: SharingSplit
    ) async throws {
        let pane = split.recipient.terminal
        let editor = try #require(pending.question.currentEditor())
        let token = "(\(draft.excerpt.id):1–2)."
        let reply = "\u{1b}[2J\u{1b}[HRequested 30 seconds \(token)\r\nHow long did it wait?"
        try await split.recipient.presentUpdate(reply)
        try #require(split.window.firstResponder === editor)
        try split.control("Show Terminal").performClick(nil)
        pane.setSelectedRange((pane.string as NSString).range(of: token))
        try split.fixture.app.pressSelectionButton("Show lines 1–2", in: split.window)
        let reader = try #require(draft.reader)
        try #require(reader.textView.accessibilitySelectedText() == draft.excerpt.text)
        try #require(draft.excerpt.text.utf16.count == 57)
        try inspectCompactPrompt(draft, in: split, stage: "first")
        try split.fixture.app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: reader.textView)
        try #require(split.window.firstResponder === pane && pending.lastQueued == nil)
        try #require(reader.sidebar?.current?.sharing === pending)
        try #require(reader.sidebar?.panel?.approval == nil)
    }

    private func inspectCompactPrompt(
        _ draft: TerminalSelectionSharing, in split: SharingSplit, stage: String
    )
        throws
    {
        let reader = try #require(draft.reader)
        let button = try split.control("Prompt")
        try #require(button.accessibilityLabel() == "Exact prompt")
        try #require(
            button.image == nil && button.visibleRect.width >= button.intrinsicContentSize.width)
        try #require(reader.status.visibleRect.width >= reader.status.intrinsicContentSize.width)
        try #require(button.accessibilityPerformPress())
        try verifyVisiblePrompt(draft)
        try #require(button.accessibilityPerformPress())
        try #require(button.image == nil && button.title == "Prompt")
        try #require(draft.disclosure.scroll.isHidden)
        try #require(split.window.firstResponder === reader.textView)
        try #require(split.recipient.terminal.rows == 24)
        try captureReview(split.window, name: stage + "-return")
    }

    private func typeMissingFact(in split: SharingSplit, bytes: inout Data) async throws {
        let app = split.fixture.app
        let pane = split.recipient.terminal
        try app.type("\u{f702}", keyCode: UInt16(kVK_LeftArrow), in: pane, modifiers: .shift)
        bytes.append(contentsOf: "\u{1b}[1;2D".utf8)
        try await verifyPastedBytes(bytes, at: split.bytes)
        pane.sendText("12 seconds")
        bytes.append(contentsOf: "12 seconds".utf8)
        try await verifyPastedBytes(bytes, at: split.bytes)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: pane)
        bytes.append(13)
        try await verifyPastedBytes(bytes, at: split.bytes)
    }

    private func checkSecondReply(_ draft: TerminalSelectionSharing, in split: SharingSplit)
        async throws
    {
        let view = split.recipient.terminal
        let token = "[\(draft.excerpt.id):1–2]"
        try await split.recipient.presentUpdate("\u{1b}[2J\u{1b}[HUpload succeeded \(token)")
        view.setSelectedRange((view.string as NSString).range(of: token))
        let shortcut = try split.fixture.app.keyEvent(
            "R", keyCode: UInt16(kVK_ANSI_R), in: split.window, modifiers: [.command, .shift])
        split.recipient.dataReceived(slice: Array("\r\nWorking".utf8)[...])
        try #require(view.displayedRevision != split.recipient.liveRevision)
        try #require(
            split.fixture.app.application.mainMenu?.performKeyEquivalent(with: shortcut) == true)
        let reader = try #require(draft.reader)
        try #require(draft.excerpt.text.utf16.count == 51)
        try #require(reader.textView.accessibilitySelectedText() == draft.excerpt.text)
        try #require(reader.status.stringValue == "Lines 1–2")
        try inspectCompactPrompt(draft, in: split, stage: "second")
        try #require(try split.control("Done").accessibilityPerformPress())
        try #require(split.window.firstResponder === view)
    }

    private func finishUploadCommand(in split: SharingSplit) async throws {
        try #require(split.window.makeFirstResponder(split.human.terminal))
        split.human.terminal.sendText("xx\r")
        try await waitFor("the unchanged command") {
            split.human.terminal.string.contains("\npending-xx")
        }
        #expect(split.fixture.board.changeCount == split.changes)
    }
}
