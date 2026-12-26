// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func aBlockedPastePreservesBothPanesInput(typeWhileBlocked: Bool) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(SharingSplit.reader(in: home, bulk: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        try await split.pair()
        let reserve = typeWhileBlocked ? 2 : 0
        let draft = try presentLimitSample(in: split, reserve: reserve)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        editor.insertText("x", replacementRange: editor.selectedRange())
        var expected = try await startBlockedPaste(draft, in: split)
        try #require(expected.count == PrismWriter.byteLimit - reserve)
        if typeWhileBlocked { try queueKeys(after: &expected, in: split) }
        // complete() enters the last two keys and Return in the original
        // shell before it releases the raw recipient's read gate.
        try #require(split.window.makeFirstResponder(split.human.terminal))
        try await split.complete()
        try await verifyReviewedPaste(expected, in: split, writes: typeWhileBlocked ? 2 : 1)
        try #require(split.window.firstResponder === split.human.terminal)
        try await finishBlockedPaste(expected, in: split)
    }

    private func startBlockedPaste(_ draft: TerminalSelectionSharing, in split: SharingSplit)
        async throws -> Data
    {
        let prompt = draft.prompt
        let framed = Data("\u{1b}[200~\(prompt)\u{1b}[201~".utf8)
        let button = try split.review()
        try split.checkUndisclosed()
        try #require(button.accessibilityPerformPress())
        try #require(draft.lastQueued?.prompt.utf8.elementsEqual(prompt.utf8) == true)
        await drainTerminalCallbacks()
        let recipient = split.recipient
        try #require(split.window.firstResponder === recipient.terminal)
        try #require(!recipient.writer.isIdle && recipient.process.sendCount == 1)
        try #require(recipient.prepareSharedInsertion() == nil)
        try #require(!button.accessibilityPerformPress())
        try #require(recipient.process.sendCount == 1 && recipient.process.total == 0)
        try #require(try Data(contentsOf: split.bytes).isEmpty)
        try #require(try Data(contentsOf: split.input) == Data(SharingSplit.command.utf8))
        return framed
    }

    private func queueKeys(after expected: inout Data, in split: SharingSplit) throws {
        for _ in 0..<2 {
            try split.fixture.app.type(
                "y", keyCode: UInt16(kVK_ANSI_Y), in: split.recipient.terminal)
        }
        expected.append(contentsOf: "yy".utf8)
        // Both keys are pending behind the one paste with no room left.
        try #require(split.recipient.process.sendCount == 1 && split.recipient.process.total == 0)
        try #require(try Data(contentsOf: split.bytes).isEmpty)
    }

    private func finishBlockedPaste(_ expected: Data, in split: SharingSplit) async throws {
        try split.fixture.app.pressFocusPaneShortcut(in: split.window)
        let pane = split.recipient.terminal
        for _ in 0..<2 {
            try split.fixture.app.type("z", keyCode: UInt16(kVK_ANSI_Z), in: pane)
        }
        let edited = expected + Data("zz".utf8)
        try await verifyPastedBytes(edited, at: split.bytes)
        try split.fixture.app.type("\r", keyCode: UInt16(kVK_Return), in: pane)
        try await verifyPastedBytes(edited + Data([13]), at: split.bytes)
        try #require(
            try Data(contentsOf: split.input) == Data((SharingSplit.command + "xx\r").utf8))
        #expect(split.fixture.board.changeCount == split.changes)
    }

    @Test
    func questionCanCrossTheFramedLimitWithoutLosingTheDraft() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(SharingSplit.reader(in: home))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        try await split.pair()
        let draft = try presentLimitSample(in: split)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        editor.insertText("x", replacementRange: editor.selectedRange())
        let review = try split.control("Review Draft")
        #expect(draft.snapshot.pasteByteCount == PrismWriter.byteLimit)
        editor.insertText("x", replacementRange: editor.selectedRange())
        try #require(!review.isEnabled)
        #expect(draft.reader?.status.stringValue == DraftInsertionIssue.tooLarge.message)
        #expect(draft.snapshot.pasteByteCount == PrismWriter.byteLimit + 1)
        try split.checkUndisclosed()
        editor.deleteBackward(nil)
        try #require(review.isEnabled && draft.reader?.status.isHidden == true)
        editor.insertText("x", replacementRange: editor.selectedRange())
        try checkTooLargeForMenu(in: split, draft: draft)
    }

    private func presentLimitSample(in split: SharingSplit, reserve: Int = 0) throws
        -> TerminalSelectionSharing
    {
        let id = "MR7A31BFC0"
        let body = String(repeating: "x\n", count: 104_999)
        let sample = SharedDraft(
            excerpt: SharedExcerpt(id: id, text: body), question: "x", revision: 0)
        let remaining = PrismWriter.byteLimit - sample.pasteByteCount - reserve
        try #require(remaining >= 0)
        let text = body + String(repeating: "x", count: remaining)
        let board = split.fixture.board
        let draft = TerminalSelectionSharing(
            excerpt: SharedExcerpt(id: id, text: text), showSource: { false },
            copy: { board.setString($0, forType: .string) })
        let reader = TerminalReading(
            .shared(draft), log: split.fixture.activity.runtime, pasteboard: board)
        split.fixture.app.delegate.readers.present(reader, beside: split.window)
        draft.question.selectText(nil)
        return draft
    }

    private func checkTooLargeForMenu(in split: SharingSplit, draft: TerminalSelectionSharing)
        throws
    {
        try split.disconnect()
        try #require(split.window.makeFirstResponder(split.recipient.view))
        let menu = try split.fixture.insertionMenu()
        let item = try #require(menu.items.first)
        try #require(!item.isEnabled && item.title.contains("Ask with fewer lines"))
        split.fixture.app.delegate.insertSharedSelection(item)
        try split.checkUndisclosed()
        let reader = try #require(draft.reader)
        let copy = try #require(alertButton("Copy for Agent", in: reader.view))
        copy.performClick(nil)
        let entire = try #require(split.fixture.board.string(forType: .string))
        #expect(entire.utf8.elementsEqual(draft.prompt.utf8))
        #expect(split.recipient.process.sendCount == 0)
        #expect(reader.textView.string == draft.excerpt.text)
    }
}
