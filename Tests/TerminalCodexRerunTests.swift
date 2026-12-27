// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func recapLoadsJustTheSpecifiedReviewInReadingOrderAndSkipsTheOrdinaryTurn() async throws {
        let home = try makeLoginHistoryHome()
        let pair = try CodexPairFixture(home, plan: SharingSplit.shell(in: home))
        defer { pair.close() }
        try await pair.pair()
        let draft = try pair.ask()
        try await pair.simulateReruns(draft)
        try await pair.workInOtherPane()
        #expect(!pair.trace.contains("thread/items"))
        let replay = try await pair.inspect(
            "Check", name: "Run 3", line: 9, item: "c1", text: "AssertionError: 7 != 25")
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
            try reply(i < 2 ? i + 1 : i + 2, record.executions, answer)
            try await paste(draft, questions[i])
            try #require(draft.lastQueued?.run == i + 1)
            try await submit()
        }
    }

    func ordinaryRequest(_ request: String = "private turn") async throws {
        let pane = try #require(client)
        pane.paste(request)
        expected.append(Data("\u{1b}[200~\(request)\u{1b}[201~".utf8))
        writes += 1
        try await verifyInput()
        try app.type("\r", keyCode: UInt16(kVK_Return), in: pane.terminal)
        expected.append(13)
        writes += 1
        try await verifyInput()
        let file = home.appending(path: "turn-03")
        try await waitFor("the intervening request to complete") {
            (try? Data(contentsOf: file)) == Data(request.utf8)
        }
    }

    func workInOtherPane() async throws {
        try #require(window.makeFirstResponder(human.terminal))
        human.terminal.sendText("echo OK\recho pending-")
        try await waitFor("the passing run and unfinished command together") {
            self.human.terminal.string.contains("\nOK\nlive> echo pending-")
        }
        try await verifyInput()
    }

    func verifyEarlierResults(_ visit: EvidenceVisit) async throws {
        _ = try await inspect("Next", name: "Run 2", line: 5, item: "c1", text: "OK")
        #expect(requests == ["turn-05", "turn-04", "turn-02"])
        let view = try await inspect(
            "Next", name: "Run 1", line: 9, item: "c1", text: "AssertionError: 7 != 25")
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
        try app.type("z", keyCode: UInt16(kVK_ANSI_Z), in: human.terminal)
        try await waitFor("a single additional shell character") {
            self.human.terminal.string.contains("echo pending-z")
        }
        let actual = try Data(contentsOf: home.appending(path: "human"))
        try #require(actual == Data("echo OK\recho pending-z".utf8))
        try await verifyInput()
    }

    func verifyLastPaste(of draft: TerminalSelectionSharing) async throws {
        let receipt = try #require(draft.lastQueued)
        try press("Last paste")
        let prompt = try #require(draft.disclosure.scroll.documentView as? NSTextView)
        #expect(prompt.string.utf8.elementsEqual(receipt.prompt.utf8))
        #expect(!prompt.string.contains("private turn"))
        draft.reader?.textView.cancelOperation(nil)
        try await verifyInput()
    }
}
