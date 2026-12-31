// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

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

    init(_ commands: [Command], _ answer: String) {
        executions = commands
        self.answer = answer
        selection = nil
    }

    static func failure(_ answer: String) throws -> Self {
        let first = try #require(try recorded("repeatedFailure").first)
        return Self(first.executions, answer)
    }

    static func recorded(_ key: String) throws -> [Self] {
        let all = try fixture("check-reruns", as: [String: Sequence].self)
        return try #require(all[key]?.turns)
    }

    static func fixture<T: Decodable>(_ file: String, as type: T.Type) throws -> T {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appending(path: "docs/fixtures/\(file).json"))
        return try JSONDecoder().decode(type, from: data)
    }

    private struct Sequence: Decodable {
        let turns: [CodexReply]
    }
}

extension CodexPairFixture {
    /// The peer knows the reply before insertion. Verify the approved paste before
    /// Return can submit it. Neither insertion nor submission may fetch any items.
    func turn(
        _ number: Int, _ draft: TerminalSelectionSharing, _ question: String,
        _ response: CodexReply,
        beforeReturn: () throws -> Void = {}
    ) async throws {
        let reads = requests
        try reply(number, response.executions, response.answer)
        try await paste(draft, question)
        try beforeReturn()
        #expect(requests == reads)
        try await submit()
        #expect(requests == reads)
    }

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
}
