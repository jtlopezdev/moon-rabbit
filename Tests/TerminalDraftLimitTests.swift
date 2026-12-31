// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func aBlockedPastePreservesBothPanesInput(typeWhileBlocked: Bool) async throws {
        let split = try await pairedSplit(reader: { SharingSplit.reader(in: $0, bulk: true) })
        let reserve = typeWhileBlocked ? 2 : 0
        let draft = try split.presentLimitSample(reserve: reserve)
        try draft.editQuestion("x")
        var expected = try await split.startBlockedPaste(draft)
        try #require(expected.count == PrismWriter.byteLimit - reserve)
        if typeWhileBlocked { try split.queueKeys(after: &expected) }
        // complete() enters the last two keys and Return in the original
        // shell before it releases the raw recipient's read gate.
        try #require(split.window.makeFirstResponder(split.source))
        try await split.complete()
        try await split.verifyReviewedPaste(expected, writes: typeWhileBlocked ? 2 : 1)
        try #require(split.window.firstResponder === split.source)
        try await split.finishBlockedPaste(expected)
    }

    @Test
    func questionCanCrossTheFramedLimitWithoutLosingTheDraft() async throws {
        let split = try await pairedSplit(reader: { SharingSplit.reader(in: $0) })
        let draft = try split.presentLimitSample()
        let editor = try draft.editQuestion("x")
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
        try split.checkTooLargeForMenu(draft: draft)
    }
}

extension SharingSplit {
    fileprivate func startBlockedPaste(_ draft: TerminalSelectionSharing) async throws -> Data {
        let prompt = draft.prompt
        let framed = Data("\u{1b}[200~\(prompt)\u{1b}[201~".utf8)
        let button = try review()
        try perform(.expect(.undisclosed), .press(button))
        try #require(draft.lastQueued?.prompt.utf8.elementsEqual(prompt.utf8) == true)
        await drainTerminalCallbacks()
        try #require(window.firstResponder === recipient.terminal)
        try #require(!recipient.writer.isIdle && recipient.process.sendCount == 1)
        try #require(recipient.prepareSharedInsertion() == nil)
        try #require(!button.accessibilityPerformPress())
        try #require(recipient.process.sendCount == 1 && recipient.process.total == 0)
        try #require(try Data(contentsOf: bytes).isEmpty)
        try #require(try Data(contentsOf: input) == Data(SharingSplit.command.utf8))
        return framed
    }

    fileprivate func queueKeys(after expected: inout Data) throws {
        try app.type(.y, .y, in: destination)
        expected.append(contentsOf: "yy".utf8)
        // Both keys are pending behind the one paste with no room left.
        try #require(recipientWrites == 1 && recipient.process.total == 0)
        try #require(try Data(contentsOf: bytes).isEmpty)
    }

    fileprivate func finishBlockedPaste(_ expected: Data) async throws {
        try app.press(.focusOtherPane, in: window)
        let pane = destination
        try app.type(.z, .z, in: pane)
        let edited = expected + Data("zz".utf8)
        try await verifyPastedBytes(edited, at: bytes)
        try app.type(.enter, in: pane)
        try await verifyPastedBytes(edited + Data([13]), at: bytes)
        try #require(
            try Data(contentsOf: input) == Data((SharingSplit.command + "xx\r").utf8))
        #expect(clipboardUnchanged)
    }

    fileprivate func presentLimitSample(reserve: Int = 0) throws -> TerminalSelectionSharing {
        let id = "MR7A31BFC0"
        let body = String(repeating: "x\n", count: 104_999)
        let sample = SharedDraft(
            excerpt: SharedExcerpt(id: id, text: body), question: "x", revision: 0)
        let remaining = PrismWriter.byteLimit - sample.pasteByteCount - reserve
        try #require(remaining >= 0)
        let text = body + String(repeating: "x", count: remaining)
        let board = fixture.board
        let draft = TerminalSelectionSharing(
            excerpt: SharedExcerpt(id: id, text: text), showSource: { false },
            copy: { board.setString($0, forType: .string) })
        let reader = TerminalReading(
            .shared(draft), log: fixture.activity.runtime, pasteboard: board)
        app.delegate.readers.present(reader, beside: window)
        draft.question.selectText(nil)
        return draft
    }

    fileprivate func checkTooLargeForMenu(draft: TerminalSelectionSharing) throws {
        try disconnect()
        try #require(window.makeFirstResponder(recipient.view))
        let menu = try fixture.insertionMenu()
        let item = try #require(menu.items.first)
        try #require(!item.isEnabled && item.title.contains("Ask with fewer lines"))
        app.delegate.insertSharedSelection(item)
        try checkUndisclosed()
        let reader = try #require(draft.reader)
        try reader.click("Copy for Agent")
        let entire = try #require(fixture.board.string(forType: .string))
        #expect(entire.utf8.elementsEqual(draft.prompt.utf8))
        #expect(recipientWrites == 0)
        #expect(reader.textView.string == draft.excerpt.text)
    }
}
