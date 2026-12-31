// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func recapLoadsJustTheSpecifiedReviewInReadingOrderAndSkipsTheOrdinaryTurn() async throws {
        let (pair, draft) = try await codexDraft()
        try await pair.simulateReruns(draft)
        try await pair.workInOtherPane()
        #expect(!pair.trace.contains("thread/items"))
        let replay = try await pair.inspect(
            .check, .run(3, "c1", 9, "AssertionError: 7 != 25", then: (true, 2)))
        let visit = try #require(replay.reader?.visit)
        #expect(
            visit.scope.compactMap { $0.codexGrant?.turn } == [
                "turn-01", "turn-02", "turn-04", "turn-05",
            ])
        #expect(visit.results[visit.receipt]?.sources == [])
        #expect(pair.requests == ["turn-05", "turn-04"])
        try await pair.verifyEarlierResults(visit)
        try await pair.verifyNextKey()
        try await pair.verifyLastPaste(of: draft)
    }
}

extension CodexPairFixture {
    var requests: [String] {
        trace.components(separatedBy: "\n").filter { $0.hasPrefix("thread/items/list ") }
            .map { String($0.dropFirst("thread/items/list ".count)) }
    }

    func simulateReruns(_ draft: TerminalSelectionSharing) async throws {
        let sequence = try CodexReply.recorded("repeatedFailure")
        let questions = ["Tests?", "Fixed?", "Same again?", "Summarize the three runs."]
        for (i, record) in sequence.enumerated() {
            if i == 2 { try await ordinaryRequest() }
            let answer = record.answer.replacingOccurrences(of: "Replay:", with: "Run 3:")
                .replacingOccurrences(of: "Patch:", with: "Run 2:")
                .replacingOccurrences(of: "Baseline:", with: "Run 1:")
            let response = CodexReply(record.executions, answer)
            try await turn(i < 2 ? i + 1 : i + 2, draft, questions[i], response) {
                try #require(draft.lastQueued?.run == i + 1)
            }
        }
    }

    func ordinaryRequest(_ request: String = "private turn") async throws {
        let pane = try #require(client)
        pane.paste(request)
        try await verifyWrite(bracketed(request))
        try await sendReturn(to: pane)
        let file = home.appending(path: "turn-03")
        try await eventually((try? Data(contentsOf: file)) == Data(request.utf8))
    }

    func workInOtherPane() async throws {
        try #require(window.makeFirstResponder(human.terminal))
        human.terminal.sendText("echo OK\recho pending-")
        try await eventually(self.human.terminal.string.contains("\nOK\nlive> echo pending-"))
        try await verifyInput()
    }

    func verifyEarlierResults(_ visit: EvidenceVisit) async throws {
        try await inspect(.next, .run(2, "c1", 5, "OK", then: (true, 3)))
        #expect(requests == ["turn-05", "turn-04", "turn-02"])
        let view = try await inspect(
            .next, .run(1, "c1", 9, "AssertionError: 7 != 25", then: (false, 4)))
        #expect(visit.displayed?.run?.codexGrant?.turn == "turn-01")
        let repeated = try #require(visit.scope.first { $0.codexGrant?.turn == "turn-04" })
        #expect(visit.displayed?.output == visit.results[repeated]?.sources.first?.output)
        #expect(visit.displayed?.run?.codexGrant != repeated.codexGrant)
        #expect(requests == ["turn-05", "turn-04", "turn-02", "turn-01", "turn-01"])
        #expect(!visit.hasNext && visibleDraftButton("Next", in: view.reader?.view ?? view) == nil)
        _ = try visibleText("    self.assertEqual(next_delay(2, 25), 25)", in: view)
        try press("Done")
    }

    func verifyNextKey() async throws {
        try #require(window.firstResponder === human.terminal)
        try app.type(.z, in: human.terminal)
        try await eventually(self.human.terminal.string.contains("echo pending-z"))
        let actual = try Data(contentsOf: home.appending(path: "human"))
        try #require(actual == Data("echo OK\recho pending-z".utf8))
        try await verifyInput()
    }

    func verifyLastPaste(of draft: TerminalSelectionSharing) async throws {
        let receipt = try #require(draft.lastQueued)
        try press("Last paste")
        let prompt = try draft.promptView()
        #expect(prompt.string.utf8.elementsEqual(receipt.prompt.utf8))
        #expect(!prompt.string.contains("private turn"))
        draft.reader?.textView.cancelOperation(nil)
        try await verifyInput()
    }
}
