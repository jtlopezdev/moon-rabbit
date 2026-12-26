// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import FoundationModels

// Standalone research probe. Compile with SharedExcerpt.swift. Each first
// answer gets a fresh, tool-free on-device session and only synthetic input.
// Save the ungraded output separately from the client transport checks.
@main
private enum SharedPromptProbe {
    enum Failure: Error { case unavailable, changedFixture }

    static func main() async throws {
        let model = SystemLanguageModel.default
        guard model.isAvailable else { throw Failure.unavailable }
        for (index, id) in ["MR7A31BFC0", "MR3E612BC4", "MRF09D4A11"].enumerated() {
            for question in Question.allCases {
                let excerpt = SharedExcerpt(id: id, text: question.output)
                let variants = question.variants
                for position in variants.indices {
                    let variant = variants[(position + index) % variants.count]
                    let prompt = try variant.prompt(excerpt, question: question)
                    let record = try await ask(model, prompt, id, question, variant)
                    let bytes = try JSONEncoder().encode(record)
                    try FileHandle.standardOutput.write(contentsOf: bytes + Data([10]))
                }
            }
        }
    }

    private static func ask(
        _ model: SystemLanguageModel, _ prompt: String, _ id: String,
        _ question: Question, _ variant: Wording
    ) async throws -> Record {
        let session = LanguageModelSession(model: model, tools: [])
        let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 224)
        let tokens = try await model.tokenCount(for: prompt)
        let first = try await session.respond(to: prompt, options: options)
        let followUp: String?
        if question == .elapsed {
            followUp = try await session.respond(to: "12 seconds", options: options).content
        } else {
            followUp = nil
        }
        return Record(
            id: id, item: question.rawValue, variant: variant.rawValue, bytes: prompt.utf8.count,
            tokens: tokens, answer: first.content, followUp: followUp)
    }

    struct Record: Encodable {
        let id: String
        let item: String
        let variant: String
        let bytes: Int
        let tokens: Int
        let answer: String
        let followUp: String?
    }
}

private enum Question: String, CaseIterable {
    case requested, both, elapsed, empty, status, suite, why

    var text: String {
        switch self {
        case .requested: "How many seconds did the server request?"
        case .both: "How many attempts and which HTTP response are shown?"
        case .elapsed: "How long did the client actually wait before retrying?"
        case .empty: ""
        case .status: "What HTTP status did testDenied receive?"
        case .suite: "Which test failed, what was expected and received, and how many tests ran?"
        case .why: "Which change caused the status mismatch?"
        }
    }

    private var long: Bool { self == .status || self == .suite || self == .why }

    var variants: [Wording] {
        [.original, .narrow, long ? .specific : .scope, .full, .short]
    }

    var output: String {
        guard long else { return "upload stopped after 2 attempts\nHTTP 429  Retry-After: 30" }
        return (1...30).map { number in
            switch number {
            case 16: "[5/9] Testing GatewayTests.AuthTests/testDenied"
            case 17: "AuthTests.swift:84: error: testDenied failed"
            case 18: "XCTAssertEqual failed: got 401, expected 403"
            case 27: "Executed 9 tests, 1 failure (0 unexpected)"
            default: "Build step \(number) completed"
            }
        }.joined(separator: "\n")
    }
}

private enum Wording: String {
    case original, narrow, specific, scope, full, short

    func prompt(_ excerpt: SharedExcerpt, question: Question) throws -> String {
        let message = excerpt.prompt(question: question.text)
        let id = excerpt.id
        let current = "Cite \(id):1 or \(id):1-2."
        guard message.contains(current) else { throw SharedPromptProbe.Failure.changedFixture }
        let candidate = replacement(current, id: id)
        return message.replacingOccurrences(of: current, with: candidate)
    }

    private func replacement(_ current: String, id: String) -> String {
        switch self {
        case .original: return current
        case .narrow: return "Cite the smallest supporting range. Use \(id):1 or \(id):1-2."
        case .specific: return "Cite as \(id):line or \(id):first-last."
        case .scope: return "Use the excerpt. Ask before looking elsewhere.\n" + current
        case .full, .short:
            let how =
                self == .full
                ? " using actual line numbers. Repeat the full ID each time."
                : ". Use line numbers."
            return "Cite each fact as \(id):N or \(id):N-M" + how
        }
    }
}
