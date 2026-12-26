// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

struct CodexExecution: Equatable, Sendable {
    let item: String
    let command: String
    let exit: Int
    let output: String

    // Reopening a frozen result must preserve literal text and UTF-16 row
    // positions. String equality accepts canonically equivalent spellings.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.item == rhs.item && lhs.exit == rhs.exit
            && lhs.command.utf8.elementsEqual(rhs.command.utf8)
            && lhs.output.utf8.elementsEqual(rhs.output.utf8)
    }
}

struct CodexResult: Equatable, Sendable {
    let grant: CodexGrant
    let answer: String
    let executions: [CodexExecution]

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.grant == rhs.grant && lhs.answer.utf8.elementsEqual(rhs.answer.utf8)
            && lhs.executions == rhs.executions
    }

    init(grant: CodexGrant, entries: [CodexPage.Entry]) throws {
        try Self.checkIdentity(grant, entries)
        let items = entries.map(\.item)
        guard let first = items.first, let last = items.last,
            first.matches(grant.approved), last.type == "agentMessage",
            last.phase == "final_answer", let text = last.text, !text.isEmpty
        else { throw CodexIssue.mismatch }
        self.grant = grant
        answer = text
        executions = try items.dropFirst().dropLast().compactMap {
            try $0.execution(in: grant.binding.directory)
        }
    }

    private static func checkIdentity(_ grant: CodexGrant, _ entries: [CodexPage.Entry]) throws {
        var ids = Set<String>()
        for entry in entries {
            let id = entry.item.id
            guard entry.turnId == grant.turn, CodexHeaders.validID(id),
                ids.insert(id).inserted
            else { throw CodexIssue.mismatch }
        }
    }
}

/// Decode only fields used to establish provenance or display a recorded command.
struct CodexPage: Decodable, Sendable {
    let data: [Entry]
    let nextCursor: String?

    struct Entry: Decodable {
        let turnId: String
        let item: Item
    }

    struct Item: Decodable {
        let type: String
        let id: String
        let content: [CodexUserText]?
        let phase: String?
        let text: String?
        let command: String?
        let cwd: String?
        let status: String?
        let exitCode: Int?
        let aggregatedOutput: String?

        func matches(_ bytes: Data) -> Bool {
            guard type == "userMessage", let content, content.count == 1,
                let block = content.first, block.type == "text",
                block.textElements?.isEmpty != false
            else { return false }
            return bytes.elementsEqual(block.text.utf8)
        }

        func execution(in directory: String) throws -> CodexExecution? {
            if type == "reasoning" || (type == "agentMessage" && phase == "commentary") {
                return nil
            }
            guard type == "commandExecution", let cwd, cwd.utf8.elementsEqual(directory.utf8),
                let exitCode, (0...255).contains(exitCode),
                status == (exitCode == 0 ? "completed" : "failed")
            else { throw CodexIssue.mismatch }
            guard let command, !command.isEmpty, let aggregatedOutput else {
                throw CodexIssue.mismatch
            }
            return CodexExecution(
                item: id, command: try Self.literal(command, limit: 4096), exit: exitCode,
                output: try Self.literal(aggregatedOutput, limit: 65_536))
        }

        private static func literal(_ text: String, limit: Int) throws -> String {
            guard text.utf8.count <= limit else { throw CodexIssue.limit }
            for value in text.unicodeScalars where value != "\n" && value != "\t" {
                guard !CharacterSet.controlCharacters.contains(value) else {
                    throw CodexIssue.mismatch
                }
            }
            return text
        }
    }
}

struct CodexUserText: Decodable {
    let type: String
    let text: String
    let textElements: [Int]?

    enum CodingKeys: String, CodingKey {
        case type, text
        case textElements = "text_elements"
    }
}
