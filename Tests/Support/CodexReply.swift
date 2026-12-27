// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

struct CodexReply: Decodable {
    struct Command: Decodable {
        let item: String
        let command: String
        let output: String
        let exit: Int

        func record() -> [String: Any] {
            [
                "type": "commandExecution", "id": item,
                "status": exit == 0 ? "completed" : "failed",
                "command": command, "cwd": "<work>", "aggregatedOutput": output, "exitCode": exit,
            ]
        }
    }

    let executions: [Command]
    let answer: String
    let selection: String?

    static func recorded(_ key: String) throws -> [Self] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appending(path: "docs/fixtures/check-reruns.json")
        let data = try Data(contentsOf: url)
        let all = try JSONDecoder().decode([String: Sequence].self, from: data)
        return try #require(all[key]?.turns)
    }

    private struct Sequence: Decodable {
        let turns: [CodexReply]
    }
}

extension CodexPairFixture {
    func reply(_ number: Int, _ commands: [CodexReply.Command], _ answer: String) throws {
        var records = commands.map { $0.record() }
        records.append(["type": "reasoning", "id": "r"])
        records.append([
            "type": "agentMessage", "phase": "final_answer", "id": "a", "text": answer,
        ])
        let name = String(format: "reply-turn-%02d", number)
        try JSONSerialization.data(withJSONObject: records)
            .write(to: home.appending(path: name), options: .atomic)
    }

    func inspect(
        _ action: String, name: String, line: Int, item: String?, text: String
    ) async throws -> KeptTextView {
        try press(action)
        try await waitFor("the exact source of \(text)") {
            self.panel?.visit?.displayed != nil
        }
        let visit = try #require(panel?.visit)
        let source = try #require(visit.displayed)
        let row = try #require(source.row)
        try #require(source.name == name)
        try #require(row.number == line)
        try #require(source.source?.id == item.map(EvidenceSource.ID.init))
        let view = try #require(visit.selectedView)
        try #require(view.selectedRange() == row.range)
        try #require((view.string as NSString).substring(with: row.range) == text)
        _ = try assertVisibleGlyphs(row.range, in: view)
        try await verifyInput()
        return view
    }
}
