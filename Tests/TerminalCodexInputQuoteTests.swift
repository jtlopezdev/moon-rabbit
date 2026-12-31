// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [("not cached\nFAIL", false), ("retry later", true)])
    func mixedEvidenceQuotes(output: String, requiresChoice: Bool) async throws {
        let (pair, draft) = try await codexDraft()
        let id = draft.excerpt.id
        let retry = "Run 1 `retry later` [\(id):1-2]"
        let answer = requiresChoice ? retry : "Run 1 `cache miss` [\(id):1]\n\(retry)\nRun 1 `FAIL`"
        let command = CodexReply.Command(item: "test", command: "./test", output: output, exit: 1)
        try await pair.turn(1, draft, "What failed and why?", .init([command], answer))
        #expect(pair.requests.isEmpty)
        if requiresChoice {
            let visit = try await pair.choices(2)
            try pair.chosen("Your lines · Line 2")
            #expect(visit.displayed?.name == "Your lines" && visit.displayed?.row?.number == 2)
            try pair.chosen("Run 1 · Exit 1 · Line 1 · ./test")
            #expect(visit.displayed?.source?.id == .init("test"))
            #expect(visit.displayed?.row?.number == 1 && !visit.hasNext)
        } else {
            try await pair.follow([
                .input(1, "cache miss", next: true), .input(2, "retry later", next: true),
                .run(1, "test", 2, "FAIL"),
            ])
            #expect(pair.panel?.visit?.hasNext == false)
        }
        #expect(pair.requests == ["turn-01"])
        try await pair.finishCheck()
    }
}
