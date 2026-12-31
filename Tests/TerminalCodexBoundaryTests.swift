// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func checkStopsAtSixteenTurnsEvenWhenNewerMessagesAndResultsAreIdentical() async throws {
        let (pair, draft, receipt) = try await submittedFailure()
        let grant = try #require(receipt.codexGrant)
        for number in 2...16 { try pair.appendUnreviewedCopy(number) }
        let before = pair.headerPageCount
        try await pair.inspect(.check, .failure)
        try #require(pair.headerPageCount == before + 8)
        try #require(pair.requests == [grant.turn, grant.turn])
        try pair.press("Done")
        try pair.appendUnreviewedCopy(17)
        try await pair.expectRefusal(.limit)
        #expect(pair.headerPageCount == before + 16)
        #expect(pair.requests == [grant.turn, grant.turn])
        try await pair.verifyLastPaste(of: draft)
    }

    @Test(arguments: [(true, "cafe\u{301}"), (false, "OK")])
    func frozenCodexResultResistsReplacement(command: Bool, replacement: String) async throws {
        let (pair, draft, receipt) = try await submittedFailure()
        let grant = try #require(receipt.codexGrant)
        if command {
            try await pair.rejectWrongPrompt(receipt, grant)
            try pair.replyWithAccent("café")
        }
        try await pair.inspect(.check, command ? .run(1, "output", 1, "café") : .failure)
        let frozen = try #require(receipt.frozen)
        try pair.press("Done")
        if command {
            try pair.replyWithAccent(replacement)
        } else {
            try pair.reply(1, [], "Run 1 `\(replacement)`")
        }
        try await pair.expectRefusal(.mismatch)
        #expect(receipt.frozen == frozen)
        #expect(pair.requests == [grant.turn, grant.turn, grant.turn])
        if command {
            let previous = try #require(receipt.frozen?.sources.first)
            #expect(previous.output.utf8.elementsEqual("café".utf8))
            try await pair.verifyLastPaste(of: draft)
        } else {
            try await pair.rejectChangedThread()
        }
    }

    @Test
    func resultsStopAtThePageFrameAndCumulativeByteLimits() async throws {
        let (pair, _, receipt) = try await submittedFailure()
        // A single frame, a ninth page, then three sub-64 KiB pages totaling over 128 KiB.
        for (rows, length, reads) in [(1, 65_536, 1), (30, 10, 9), (11, 14_000, 12)] {
            try pair.replyWithRows(count: rows, length: length)
            try await pair.expectRefusal(.limit)
            try #require(pair.requests.count == reads)
        }
        try #require(receipt.frozen == nil)
        try pair.replyWithRows(count: 29, length: 128)
        try await pair.inspect(.check, .run(1, "cmd-28", 1, "last"))
        #expect(pair.requests.count == 20)
        #expect(receipt.frozen?.sources.count == 29)
        try await pair.finishCheck()
    }

    @Test
    func checkWaitsForCompletionAndNeverReadsAnUnapprovedThread() async throws {
        let (pair, draft) = try await codexDraft()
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
        try await pair.inspect(.check, .failure)
        #expect(pair.requests == [grant.turn, grant.turn])
        try await pair.finishCheck()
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

    func rejectWrongPrompt(_ receipt: EvidenceReceipt, _ grant: CodexGrant) async throws {
        let input = home.appending(path: grant.turn)
        try Data("changed".utf8).write(to: input)
        try await expectRefusal(.mismatch)
        #expect(requests == [grant.turn])
        #expect(receipt.frozen == nil)
        try grant.approved.write(to: input)
    }

    func rejectChangedThread() async throws {
        let count = requests.count
        try Data().write(to: home.appending(path: "other"))
        try await expectRefusal(.changed)
        #expect(requests.count == count)
        try await verifyInput()
    }

    func replyWithAccent(_ word: String) throws {
        let task = CodexReply.Command(item: "output", command: "./test", output: word, exit: 0)
        try reply(1, [task], "Run 1 `café`")
    }

    func replyWithRows(count: Int, length: Int) throws {
        let output = String(repeating: "r", count: length)
        let commands = (0..<count).map {
            CodexReply.Command(
                item: "cmd-\($0)", command: "./test-\($0)",
                output: $0 > 0 && $0 == count - 1 ? "last" : output, exit: 0)
        }
        try reply(1, commands, "Run 1 `last`")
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
