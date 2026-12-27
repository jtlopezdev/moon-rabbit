// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

/// Signed-in observations with local aliases. The peer returns the recorded
/// replies and output as data. No command in this file's input is executed.
private struct CheckedTrials: Decodable {
    struct Turn: Decodable {
        let name: String
        let turn: String
        let excerptID: String
        let selection: String
        let prompt: String
        let answer: String
        let executions: [CodexReply.Command]
    }

    struct Stop: Decodable {
        let source: String
        let item: String?
        let line: Int
        let selected: String
        let next: Bool
        let opened: Int
    }

    struct Trial: Decodable {
        let turns: [Turn]
        let initial: [Stop]
        let recap: [Stop]
        let revisit: Stop
        let followUp: Stop
        let packets: [Int]

        var interlude: String { "Please say only INTERVAL. No tools or commands." }

        func verifyPackets() {
            var requests = turns.map(\.prompt)
            requests.insert(interlude, at: 2)
            let lengths = requests.flatMap { [$0.utf8.count + 12, 1] }
            #expect(packets == lengths)
        }
    }

    let paired: [String: Trial]

    static func read(_ name: String) throws -> Trial {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appending(path: "docs/fixtures/reviewed-codex.json"))
        let trials = try JSONDecoder().decode(Self.self, from: data)
        return try #require(trials.paired[name])
    }
}

extension TerminalWindowTests {
    @Test
    func aRecordedInvestigationOpensBothCommandsAndAllThreeRuns() async throws {
        try await replayCheckedTrial("requested-quotes", visits: 7)
    }

    @Test
    func aRecordedDiagnosisMovesFromInputToOutputAndFromStatusToTheMismatch() async throws {
        try await replayCheckedTrial("ordinary-questions", visits: 10)
    }

    private func replayCheckedTrial(_ name: String, visits: Int) async throws {
        let trial = try CheckedTrials.read(name)
        try #require(trial.turns.count == 5 && trial.recap.count == 3)
        try #require(trial.initial.count + 5 == visits)
        trial.verifyPackets()
        let home = try makeLoginHistoryHome()
        let plan = try SharingSplit.shell(in: home)
        let file = home.appending(path: ".zshrc")
        let start = try String(contentsOf: file, encoding: .utf8)
        let output = "\nprint 'Retry-After: 25'\nprint 'The upload retried after 7 seconds.'\n"
        try (start + output).write(to: file, atomically: true, encoding: .utf8)
        let pair = try CodexPairFixture(home, plan: plan)
        defer { pair.close() }
        try await pair.replay(trial)
    }
}

extension CodexPairFixture {
    fileprivate func replay(_ trial: CheckedTrials.Trial) async throws {
        try await pair()
        let draft = try ask(trial.turns[0].selection)
        try await reproduce(trial.turns[0], in: draft, turn: 1)
        try await follow(trial.initial)
        try press("Done")
        try await reproduce(trial.turns[1], in: draft, turn: 2)
        try await ordinaryRequest(trial.interlude)
        try await reproduce(trial.turns[2], in: draft, turn: 4)
        try await reproduce(trial.turns[3], in: draft, turn: 5)
        try await workInOtherPane()
        try await follow(trial.recap)
        try press("Done")
        try await verifyNextKey()
        try await verifyLastPaste(of: draft)
        try await challenge(trial)
        #expect(!requests.contains("turn-03"))
        #expect(trial.packets.reduce(0, +) == expected.count && trial.packets.count == writes)
        try await verifyInput()
    }

    private func reproduce(
        _ turn: CheckedTrials.Turn, in draft: TerminalSelectionSharing, turn number: Int
    ) async throws {
        try #require(turn.turn == "turn-\(number)" && turn.selection == draft.excerpt.text)
        let question = try #require(turn.prompt.split(separator: "\n").dropFirst().first)
        let answer = turn.answer.replacingOccurrences(of: turn.excerptID, with: draft.excerpt.id)
        let approved = turn.prompt.replacingOccurrences(of: turn.excerptID, with: draft.excerpt.id)
        let reads = requests
        try reply(number, turn.executions, answer)
        try await paste(draft, String(question))
        let actual = try #require(draft.lastQueued?.prompt)
        try #require(actual.utf8.elementsEqual(approved.utf8))
        try await submit()
        #expect(requests == reads && panel?.checkedPaste?.name == turn.name)
    }

    private func follow(_ stops: [CheckedTrials.Stop]) async throws {
        for (i, stop) in stops.enumerated() {
            _ = try await inspect(
                i == 0 ? "Check" : "Next", name: stop.source, line: stop.line, item: stop.item,
                text: stop.selected)
            let visit = try #require(panel?.visit)
            try #require(visit.hasNext == stop.next)
            #expect(visit.results.count == stop.opened)
        }
    }

    private func challenge(_ trial: CheckedTrials.Trial) async throws {
        try await follow([trial.revisit])
        let mismatch = trial.turns[4].selection
        if trial.revisit.line == 14 {
            try chosen("Run 3")
            let reading = try #require(panel?.visit?.reader)
            try app.findInResult(mismatch, in: reading, window: window)
            let picker = try #require(panel?.visit?.sourcePicker)
            #expect(picker.title == "Run 3 · Exit 1 · Line 9")
        }
        let selected = try #require(panel?.visit?.selectedView)
        #expect(selected.accessibilitySelectedText() == mismatch)
        _ = try visibleText("    self.assertEqual(next_delay(2, 25), 25)", in: selected)
        try app.pressSelectionButton("Ask", in: window)
        let row = try #require(app.delegate.readers.drafts.last?.sharing)
        try await reproduce(trial.turns[4], in: row, turn: 6)
        try await follow([trial.followUp])
        #expect(panel?.visit?.scope.map(\.name) == ["Run 5"])
        try press("Done")
        #expect(window.firstResponder === client?.terminal)
    }
}
