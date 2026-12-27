// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func editingTheLastPasteShowsTheNewRunNameAndOnlyThatDraftCanBeInserted() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let draft = try pair.ask()
        let first = try await pair.offerFailure(draft)
        try pair.press("Show Draft")
        try pair.press("Last paste")
        let preview = try #require(draft.disclosure.scroll.documentView as? NSTextView)
        try #require(preview.string.utf8.elementsEqual(first.codexGrant?.approved ?? Data()))
        try #require(draft.disclosure.showingQueued)
        draft.question.selectText(nil)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        let edit = "Still failing?"
        editor.insertText(
            edit, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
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
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let first = try pair.ask()
        let receipt = try await pair.offerFailure(first)
        let question = try await pair.askOnlyAboutTheMismatch()
        try pair.showOriginal()
        #expect(pair.panel?.visit?.displayed?.run?.codexGrant?.turn == "turn-01")
        #expect(pair.panel?.visit?.displayed?.source?.id == .init("c1"))
        #expect(pair.panel?.visit?.selectedView?.selectedRange().length == 23)
        try pair.press("Done")
        try #require(pair.window.sharingSidebar?.current?.sharing === question)
        let answer =
            "Run 2 \u{60}AssertionError: 7 != 25\u{60} [\(question.excerpt.id):1]\nWhich value was expected?"
        try pair.reply(2, [], answer)
        try await pair.paste(question, "Can you tell which value was required?")
        try await pair.submit()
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
    func recheckingCanNeverReplaceAnEarlierResultOrDiscloseAnotherTurn() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let draft = try pair.ask()
        let receipt = try await pair.offerFailure(draft)
        try pair.press("Check")
        try await waitFor("the saved failure") { pair.panel?.visit?.displayed != nil }
        let frozen = try #require(receipt.frozen)
        try pair.press("Done")
        try pair.reply(1, [], "Run 1 \u{60}OK\u{60}")
        try await pair.expectRefusal(.mismatch)
        #expect(receipt.frozen == frozen)
        let n = pair.requests.count
        try Data().write(to: pair.home.appending(path: "other"))
        try await pair.expectRefusal(.changed)
        #expect(pair.requests.count == n)
        try await pair.verifyInput()
    }

    @Test
    func aBareLineNumberDoesNotPickAResultAndThePersonCanChooseOne() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let draft = try pair.ask()
        let passing = try CodexReply.recorded("repeatedFailure")[1].executions
        try pair.reply(1, passing, "All tests passed, see line 5.")
        try await pair.paste(draft, "Check it.")
        try await pair.submit()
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
        try pair.app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: text)
        #expect(pair.window.firstResponder === pair.client?.terminal)
        try await pair.verifyInput()
    }
}

extension CodexPairFixture {
    func offerFailure(_ draft: TerminalSelectionSharing) async throws -> EvidenceReceipt {
        let commands = try CodexReply.recorded("repeatedFailure")[0].executions
        try reply(1, commands, "Run 1 \u{60}AssertionError: 7 != 25\u{60}")
        try await paste(draft, "Check the tests.")
        try await submit()
        return try #require(panel?.checkedPaste)
    }

    func expectRefusal(_ issue: EvidenceIssue) async throws {
        try press("Check")
        try await waitFor("explanation of the refused check") {
            self.panel?.visit?.reader?.textView.string == issue.message(for: "Codex")
        }
        #expect(panel?.visit?.displayed == nil)
        #expect(panel?.visit?.results.isEmpty == true)
        try press("Done")
    }

    func askOnlyAboutTheMismatch() async throws -> TerminalSelectionSharing {
        let error = "AssertionError: 7 != 25"
        _ = try await inspect("Check", name: "Run 1", line: 9, item: "c1", text: error)
        let reading = try fixture.open("Ask About Selection…")
        let draft = try #require(reading.sharing)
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
        let selected = try await inspect(
            "Check", name: "Your lines", line: 1, item: nil, text: draft.excerpt.text)
        #expect(panel?.visit?.scope.map(\.name) == ["Run 2"])
        #expect(requests == ["turn-01", "turn-01", "turn-02"])
        try app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: selected)
        try #require(window.firstResponder === client?.terminal)
    }
}
