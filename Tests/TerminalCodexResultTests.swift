// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func checkReadsReviewedCommandsInAnswerOrderAndAsksAboutOneSelectedRow() async throws {
        let home = try makeLoginHistoryHome().resolvingSymlinksInPath()
        let pair = try CodexPairFixture(home, plan: SharingSplit.shell(in: home))
        defer { pair.close() }
        try await pair.pair()
        let draft = try pair.ask()
        let run = try #require(try CodexReply.recorded("repeatedFailure").first)
        let statement = "    return min(45, delay)"
        let failure = "AssertionError: 7 != 25"
        try pair.reply(
            1, run.executions,
            "Run 1 return — \u{60}\(statement)\u{60}\nRun 1 failure — \u{60}\(failure)\u{60}")
        try await pair.paste(draft, "Why does it fail?")
        try #require(draft.lastQueued?.prompt.contains("Run 1.") == true)
        try await pair.submit()
        try #require(!pair.trace.contains("thread/items"))
        try #require(pair.window.makeFirstResponder(pair.human.terminal))
        _ = try await pair.inspect("Check", name: "Run 1", line: 8, item: "c2", text: statement)
        let view = try await pair.inspect("Next", name: "Run 1", line: 9, item: "c1", text: failure)
        _ = try visibleText("    self.assertEqual(next_delay(2, 25), 25)", in: view)
        try await checkFollowUp(pair, source: draft, failure: failure)
    }

    private func checkFollowUp(
        _ pair: CodexPairFixture, source: TerminalSelectionSharing, failure: String
    ) async throws {
        try pair.app.pressSelectionButton("Ask", in: pair.window)
        let second = try #require(pair.app.delegate.readers.drafts.last?.sharing)
        try #require(second !== source)
        try #require(second.excerpt.text == failure)
        try #require(!second.prompt.contains("self.assert") && !second.prompt.contains("retry.py"))
        try #require(second.lastQueued == nil && source.lastQueued != nil)
        try #require(second.question.currentEditor() != nil && pair.panel?.visit == nil)
        try await pair.verifyInput()
    }
}
