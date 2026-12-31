// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func checkReadsReviewedCommandsInAnswerOrderAndAsksAboutOneSelectedRow() async throws {
        let home = try temporaryHome().resolvingSymlinksInPath()
        let pair = try CodexPairFixture(home, plan: SharingSplit.shell(in: home))
        try await pair.pair()
        let draft = try pair.ask()
        let statement = "    return min(45, delay)"
        let failure = ExpectedRow.failure.selected
        let reply = try CodexReply.failure(
            "Run 1 return — `\(statement)`\nRun 1 failure — `\(failure)`")
        try await pair.turn(1, draft, "Why does it fail?", reply) {
            try #require(draft.lastQueued?.prompt.contains("Run 1.") == true)
        }
        try #require(!pair.trace.contains("thread/items"))
        try #require(pair.window.makeFirstResponder(pair.human.terminal))
        try await pair.inspect(.check, .run(1, "c2", 8, statement, then: (true, 1)))
        let view = try await pair.inspect(.next, .failure)
        _ = try visibleText("    self.assertEqual(next_delay(2, 25), 25)", in: view)
        try await checkFollowUp(pair, source: draft, failure: failure)
    }

    private func checkFollowUp(
        _ pair: CodexPairFixture, source: TerminalSelectionSharing, failure: String
    ) async throws {
        let second = try pair.askSelection()
        try #require(second !== source)
        try #require(second.excerpt.text == failure)
        try #require(!second.prompt.contains("self.assert") && !second.prompt.contains("retry.py"))
        try #require(second.lastQueued == nil && source.lastQueued != nil)
        try #require(second.question.currentEditor() != nil && pair.panel?.visit == nil)
        try await pair.verifyInput()
    }

    @Test
    func editingTheLastPasteShowsTheNewRunNameAndOnlyThatDraftCanBeInserted() async throws {
        let (pair, draft, first) = try await submittedFailure()
        try pair.press("Show Draft")
        try pair.press("Last paste")
        let preview = try draft.promptView()
        try #require(preview.string.utf8.elementsEqual(first.codexGrant?.approved ?? Data()))
        try #require(draft.disclosure.showingQueued)
        let edit = "Still failing?"
        try pair.edit(draft, edit)
        try #require(!draft.disclosure.showingQueued && !draft.disclosure.scroll.isHidden)
        let second = draft.prompt
        try #require(second.contains("Run 2.") && !second.contains("Run 1."))
        try #require(preview.string.utf8.elementsEqual(second.utf8))
        try await pair.verifyInput()
        try await pair.paste(draft, edit)
        try #require(draft.lastQueued?.prompt.utf8.elementsEqual(second.utf8) == true)
        try await pair.submit()
        try await pair.verifyLastPaste(of: draft)
    }

    @Test
    func aQuestionAboutOneResultOpensTheSameSourceThenStartsANewReview() async throws {
        let (pair, first, receipt) = try await submittedFailure()
        let question = try await pair.askOnlyAboutTheMismatch()
        try pair.showOriginal()
        #expect(pair.panel?.visit?.displayed?.run?.codexGrant?.turn == "turn-01")
        #expect(pair.panel?.visit?.displayed?.source?.id == .init("c1"))
        #expect(pair.panel?.visit?.selectedView?.selectedRange().length == 23)
        try pair.press("Done")
        try #require(pair.window.sharingSidebar?.current?.sharing === question)
        let answer =
            "Run 2 `AssertionError: 7 != 25` [\(question.excerpt.id):1]\nWhich value was expected?"
        try await pair.turn(
            2, question, "Can you tell which value was required?", .init([], answer))
        try await pair.inspectSelectionQuote(question)
        first.reader?.close()
        #expect(receipt.frozen == nil && receipt.codexGrant == nil)
        try pair.press("Show Draft")
        try pair.showOriginal()
        #expect(pair.panel?.visit == nil)
        #expect(question.reader?.status.stringValue.contains("Original unavailable") == true)
        try await pair.verifyInput()
    }

    @Test
    func aBareLineNumberDoesNotPickAResultAndThePersonCanChooseOne() async throws {
        let (pair, draft) = try await codexDraft()
        let passing = try CodexReply.recorded("repeatedFailure")[1].executions
        try await pair.turn(1, draft, "Check it.", .init(passing, "All tests passed, see line 5."))
        try pair.press("Check")
        try await waitFor("a named choice with no inferred position") {
            pair.panel?.visit?.reader?.textView.string.contains("No exact quote") == true
        }
        let visit = try #require(pair.panel?.visit)
        #expect(visit.displayed == nil && !visit.hasNext)
        try pair.chosen("Run 1")
        let text = try #require(visit.selectedView)
        #expect(visit.displayed?.row == nil)
        #expect(text.selectedRange().length == 0)
        #expect(text.string == passing[0].output)
        try pair.app.type(.escape, in: text)
        #expect(pair.window.firstResponder === pair.client?.terminal)
        try await pair.verifyInput()
    }
}

extension CodexPairFixture {
    func offerFailure(_ draft: TerminalSelectionSharing) async throws -> EvidenceReceipt {
        try await turn(1, draft, "Check the tests.", .failure("Run 1 `AssertionError: 7 != 25`"))
        return try #require(panel?.checkedPaste)
    }

    func askOnlyAboutTheMismatch() async throws -> TerminalSelectionSharing {
        let error = ExpectedRow.failure.selected
        try await inspect(.check, .failure)
        let (_, draft) = try fixture.openQuestion()
        #expect(draft.excerpt.text == error && draft.excerpt.lineCount == 1)
        #expect(!draft.prompt.contains("self.assert") && !draft.prompt.contains("test_rate_limit"))
        #expect(draft.lastQueued == nil && draft.question.currentEditor() != nil)
        return draft
    }

    func showOriginal() throws {
        let host = try #require(panel)
        let menu = try #require((visibleDraftButton("1 line", in: host) as? NSPopUpButton)?.menu)
        menu.delegate?.menuNeedsUpdate?(menu)
        menu.update()
        let item = try #require(menu.item(withTitle: "Show in Check"))
        try #require(item.isEnabled)
        menu.performActionForItem(at: menu.index(of: item))
    }

    func inspectSelectionQuote(_ draft: TerminalSelectionSharing) async throws {
        let selected = try await inspect(.check, .input(1, draft.excerpt.text))
        #expect(panel?.visit?.scope.map(\.name) == ["Run 2"])
        #expect(requests == ["turn-01", "turn-01", "turn-02"])
        try app.type(.escape, in: selected)
        try #require(window.firstResponder === client?.terminal)
    }
}
