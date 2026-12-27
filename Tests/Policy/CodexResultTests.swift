// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MoonRabbit

struct CodexResultTests {
    typealias Item = [String: Any]
    private let grant = CodexGrant(
        binding: CodexBinding(generation: UUID(), thread: "pinned", directory: "/tmp/é"),
        turn: "t", approved: Data("café".utf8))
    private var message: Item {
        ["type": "userMessage", "id": "ask", "content": [["type": "text", "text": "café"]]]
    }
    private var command: Item {
        [
            "type": "commandExecution", "id": "cmd", "command": "make check",
            "cwd": grant.binding.directory, "aggregatedOutput": "before\n\t🐇\nOK\n",
            "status": "completed", "exitCode": 0,
        ]
    }
    private var final: Item {
        ["type": "agentMessage", "id": "say", "phase": "final_answer", "text": "Run 3"]
    }

    private func result(_ items: [Item], turn: String = "t") throws -> EvidenceResult {
        let page = ["data": items.map { ["turnId": turn, "item": $0] }]
        let data = try JSONSerialization.data(withJSONObject: page)
        let entries = try JSONDecoder().decode(CodexPage.self, from: data).data
        return try EvidenceResult(grant: grant, entries: entries)
    }

    private func variant(_ item: Item, _ changes: Item) -> Item {
        item.merging(changes) { _, incoming in incoming }
    }

    @Test
    func identityAndPromptMustMatchExactlyBeforeExposingAnyItems() throws {
        let altered = variant(message, ["content": [["type": "text", "text": "cafe\u{301}"]]])
        let mixed = variant(message, ["content": [["type": "image", "text": "café"]]])
        let extra = variant(
            message, ["content": [["type": "text", "text": "café", "text_elements": [1]]]])
        for first in [altered, mixed, extra, variant(message, ["content": []]), command] {
            #expect(throws: EvidenceIssue.mismatch) { try result([first, final]) }
        }
        #expect(throws: EvidenceIssue.mismatch) { try result([message, final], turn: "other") }
        #expect(throws: EvidenceIssue.mismatch) { try result([message, command, command, final]) }
        #expect(throws: EvidenceIssue.mismatch) {
            try result([message, variant(final, ["id": ""])])
        }
        #expect(throws: EvidenceIssue.mismatch) { try result([message, command]) }
        #expect(throws: EvidenceIssue.mismatch) {
            try result([message, variant(final, ["text": ""])])
        }
        #expect(throws: EvidenceIssue.mismatch) { try result([]) }
    }

    @Test
    func frozenResultsRequireTheSameExecutionAndLiteralSpelling() throws {
        let accent = "cafe\u{301}"
        let task = variant(command, ["command": "café", "aggregatedOutput": "café"])
        let answer = variant(final, ["text": "café"])
        let frozen = try result([message, task, answer])
        #expect(frozen == (try result([message, task, answer])))
        let items: [Item] = [
            ["id": "new"], ["command": accent], ["aggregatedOutput": accent],
            ["status": "failed", "exitCode": 1],
        ]
        for change in items {
            let changed = try result([message, variant(task, change), answer])
            #expect(frozen != changed)
        }
        let changed = try result([message, task, variant(answer, ["text": accent])])
        #expect(frozen != changed)
    }

    @Test
    func onlyCompleteLocalCommandsWithConsistentExitAndLiteralOutputCanBeRead() throws {
        for changed: Item in [
            ["type": "agentMessage"], ["type": "fileChange", "phase": "commentary"],
            ["type": "fileChange"], ["cwd": "/tmp/e\u{301}"], ["exitCode": 1], ["status": "failed"],
            ["exitCode": -1], ["exitCode": 256], ["command": ""], ["command": "a\u{1b}"],
            ["aggregatedOutput": "\rOK"], ["aggregatedOutput": NSNull()],
        ] {
            let bad = variant(command, changed)
            #expect(throws: EvidenceIssue.mismatch) { try result([message, bad, final]) }
        }
        let failed = variant(
            command, ["exitCode": 255, "status": "failed", "aggregatedOutput": ""])
        let checked = try result([message, failed, final])
        #expect(checked.sources.first?.command?.exit == 255)
        #expect(checked.sources.first?.output.isEmpty == true)
        let recap = try result([message, ["type": "reasoning", "id": "r"], final])
        #expect(recap.sources.isEmpty)
        #expect(recap.answer == "Run 3")
    }

    @Test
    func bothItemLimitsCountLiteralUTF8Bytes() throws {
        for (field, limit) in [("command", 4096), ("aggregatedOutput", 65_536)] {
            let exact = String(repeating: "🐇", count: limit / 4)
            let max = variant(command, [field: exact])
            #expect(try result([message, max, final]).sources.count == 1)
            let long = variant(command, [field: exact + "x"])
            #expect(throws: EvidenceIssue.limit) { try result([message, long, final]) }
        }
    }

    @Test
    func sameQuoteInSeparateCommandsIsAChoiceEvenIfTheyHaveTheSameExitStatus() throws {
        let note = ["type": "agentMessage", "id": "n", "phase": "commentary"]
        let again = variant(command, ["id": "cmd2"])
        let checked = try result([message, command, note, again, final])
        let quote = EvidenceQuote(source: "Run 3", text: "OK")
        let found = try checked.matches(quote, in: "Run 3")
        #expect(found.map(\.source.id) == [.init("cmd"), .init("cmd2")])
        #expect(found.map(\.row.number) == [3, 3])
        #expect(throws: EvidenceIssue.mismatch) {
            try checked.matches(EvidenceQuote(source: "Run 2", text: "OK"), in: "Run 3")
        }
        let output = String(repeating: "OK\n", count: 16)
        let many = variant(command, ["aggregatedOutput": output])
        let exactly = try result([message, many, final])
        #expect(try exactly.matches(quote, in: "Run 3").count == 16)
        let tooMany = try result([message, many, again, final])
        #expect(throws: EvidenceIssue.limit) { try tooMany.matches(quote, in: "Run 3") }
    }
}
