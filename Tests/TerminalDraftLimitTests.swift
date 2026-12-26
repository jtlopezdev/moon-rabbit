// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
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
        let review = try split.control("Review in Right Pane")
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

    private func presentLimitSample(in split: SharingSplit) throws -> TerminalSelectionSharing {
        let id = "MR7A31BFC0"
        let body = String(repeating: "x\n", count: 104_999)
        let sample = SharedDraft(
            excerpt: SharedExcerpt(id: id, text: body), question: "x", revision: 0)
        let remaining = PrismWriter.byteLimit - sample.pasteByteCount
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
        try split.control("Disconnect").performClick(nil)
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
