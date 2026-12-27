// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func checkStopsAtSixteenTurnsEvenWhenNewerMessagesAndResultsAreIdentical() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let draft = try pair.ask()
        let receipt = try await pair.offerFailure(draft)
        let grant = try #require(receipt.codexGrant)
        for number in 2...16 { try pair.appendUnreviewedCopy(number) }
        let before = pair.headerPageCount
        _ = try await pair.inspect(
            "Check", name: "Run 1", line: 9, item: "c1", text: "AssertionError: 7 != 25")
        try #require(pair.headerPageCount == before + 8)
        try #require(pair.requests == [grant.turn, grant.turn])
        try pair.press("Done")
        try pair.appendUnreviewedCopy(17)
        try await pair.expectRefusal(.limit)
        #expect(pair.headerPageCount == before + 16)
        #expect(pair.requests == [grant.turn, grant.turn])
        try await pair.verifyLastPaste(of: draft)
    }

    @Test
    func reviewedTurnsRefuseWrongPromptsAndChangesWithoutLoadingUnrelatedPages() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let draft = try pair.ask()
        let receipt = try await pair.offerFailure(draft)
        let grant = try #require(receipt.codexGrant)
        let input = pair.home.appending(path: grant.turn)
        try Data("changed".utf8).write(to: input)
        try await pair.expectRefusal(.mismatch)
        #expect(pair.requests == [grant.turn])
        #expect(receipt.frozen == nil)
        try grant.approved.write(to: input)
        try pair.replyWithAccent("café")
        _ = try await pair.inspect("Check", name: "Run 1", line: 1, item: "output", text: "café")
        try pair.press("Done")
        try pair.replyWithAccent("cafe\u{301}")
        try await pair.expectRefusal(.mismatch)
        let previous = try #require(receipt.frozen?.sources.first)
        #expect(previous.output.utf8.elementsEqual("café".utf8))
        #expect(pair.requests == [grant.turn, grant.turn, grant.turn])
        try await pair.verifyLastPaste(of: draft)
    }

    @Test
    func resultsStopAtThePageFrameAndCumulativeByteLimits() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let receipt = try await pair.offerFailure(pair.ask())
        try pair.replyWithRows(count: 1, length: 65_536)
        try await pair.expectRefusal(.limit)
        try #require(pair.requests.count == 1)
        try pair.replyWithRows(count: 30, length: 10)
        try await pair.expectRefusal(.limit)
        try #require(pair.requests.count == 9)
        // Three pages below 64 KiB each would cumulatively exceed 128 KiB.
        try pair.replyWithRows(count: 11, length: 14_000)
        try await pair.expectRefusal(.limit)
        try #require(pair.requests.count == 12 && receipt.frozen == nil)
        try pair.replyWithRows(count: 29, length: 128)
        _ = try await pair.inspect("Check", name: "Run 1", line: 1, item: "cmd-28", text: "last")
        #expect(pair.requests.count == 20)
        #expect(receipt.frozen?.sources.count == 29)
        try pair.press("Done")
        try await pair.verifyInput()
    }

    @Test
    func checkWaitsForCompletionAndNeverReadsAnUnapprovedThread() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let draft = try pair.ask()
        let working = pair.home.appending(path: "working")
        try Data().write(to: working)
        let receipt = try await pair.offerFailure(draft)
        let grant = try #require(receipt.codexGrant)
        try await pair.expectRefusal(.unfinished)
        let review = try #require(pair.target?.evidence)
        await #expect(throws: EvidenceIssue.unfinished) { try await review.prepare(draft.snapshot) }
        #expect(pair.requests.isEmpty && receipt.frozen == nil)
        try FileManager.default.removeItem(at: working)
        let codex = try #require(pair.target?.codexClient)
        try await pair.rejectOtherIdentity(grant, in: codex)
        _ = try await pair.inspect(
            "Check", name: "Run 1", line: 9, item: "c1", text: "AssertionError: 7 != 25")
        #expect(pair.requests == [grant.turn, grant.turn])
        try pair.press("Done")
        try await pair.verifyInput()
    }
}

extension CodexPairFixture {
    fileprivate var headerPageCount: Int {
        trace.split(separator: "\n").count { $0.hasPrefix("thread/turns/list ") }
    }

    fileprivate func appendUnreviewedCopy(_ number: Int) throws {
        // Only the server's history changes. No paste or Return grants access to these copies.
        for prefix in ["turn-", "reply-turn-"] {
            try FileManager.default.copyItem(
                at: home.appending(path: prefix + "01"),
                to: home.appending(path: prefix + String(format: "%02d", number)))
        }
    }

    func replyWithAccent(_ word: String) throws {
        let task = CodexReply.Command(item: "output", command: "./test", output: word, exit: 0)
        try reply(1, [task], "Run 1 \u{60}café\u{60}")
    }

    func replyWithRows(count: Int, length: Int) throws {
        let output = String(repeating: "r", count: length)
        let commands = (0..<count).map {
            CodexReply.Command(
                item: "cmd-\($0)", command: "./test-\($0)",
                output: $0 > 0 && $0 == count - 1 ? "last" : output, exit: 0)
        }
        try reply(1, commands, "Run 1 \u{60}last\u{60}")
    }

    func rejectOtherIdentity(_ grant: CodexGrant, in review: CodexEvidence) async throws {
        let traceBefore = trace
        let binding = CodexBinding(
            generation: UUID(), thread: grant.binding.thread, directory: grant.binding.directory)
        let other = CodexGrant(
            binding: binding, turn: grant.turn, approved: grant.approved)
        await #expect(throws: EvidenceIssue.changed) {
            try await review.history.read(other, allowing: review.loaded)
        }
        #expect(traceBefore == trace)
        let missing = CodexGrant(
            binding: grant.binding, turn: "unknown", approved: grant.approved)
        await #expect(throws: EvidenceIssue.mismatch) {
            try await review.history.read(missing, allowing: review.loaded)
        }
        #expect(requests.isEmpty)
    }
}
