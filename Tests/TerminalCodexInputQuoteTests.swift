// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func aReplyCanQuoteBothTheInputAndTheCommandWithoutConfusingTheTwo() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let draft = try pair.ask()
        let id = draft.excerpt.id
        let answer = """
            Run 1 \u{60}cache miss\u{60} [\(id):1]
            Run 1 \u{60}retry later\u{60} [\(id):1-2]
            Run 1 \u{60}FAIL\u{60}
            """
        try await pair.submitMixedReply(draft, output: "not cached\nFAIL", answer: answer)
        _ = try await pair.inspect(
            "Check", name: "Your lines", line: 1, item: nil, text: "cache miss")
        _ = try await pair.inspect(
            "Next", name: "Your lines", line: 2, item: nil, text: "retry later")
        _ = try await pair.inspect("Next", name: "Run 1", line: 2, item: "test", text: "FAIL")
        #expect(pair.panel?.visit?.hasNext == false)
        #expect(pair.requests == ["turn-01"])
        try pair.press("Done")
        try await pair.verifyInput()
    }

    @Test
    func aQuotedInputAlsoPrintedByACommandNeedsAnExplicitChoice() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let draft = try pair.ask()
        let answer = "Run 1 \u{60}retry later\u{60} [\(draft.excerpt.id):1-2]"
        try await pair.submitMixedReply(draft, output: "retry later", answer: answer)
        try pair.press("Check")
        try await waitFor("both the approved input and the command named as choices") {
            pair.panel?.visit?.choices.count == 2
        }
        let visit = try #require(pair.panel?.visit)
        #expect(visit.displayed == nil && visit.selectedView == nil)
        try pair.chosen("Your lines · Line 2")
        #expect(visit.displayed?.name == "Your lines" && visit.displayed?.row?.number == 2)
        try pair.chosen("Run 1 · Exit 1 · Line 1 · ./test")
        #expect(visit.displayed?.source?.id == .init("test"))
        #expect(visit.displayed?.row?.number == 1 && !visit.hasNext)
        #expect(pair.requests == ["turn-01"])
        try pair.press("Done")
        try await pair.verifyInput()
    }
}

extension CodexPairFixture {
    func submitMixedReply(_ draft: TerminalSelectionSharing, output: String, answer: String)
        async throws
    {
        let command = CodexReply.Command(item: "test", command: "./test", output: output, exit: 1)
        try reply(1, [command], answer)
        try await paste(draft, "What failed and why?")
        try await submit()
        #expect(requests.isEmpty)
    }
}
