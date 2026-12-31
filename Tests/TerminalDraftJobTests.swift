// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func draftJobSurvivesTypingButExpiresAfterAnInterveningJob() async throws {
        let (_, agent, bytes) = try await manualDraftTarget()
        let watch = try #require(agent.watchDraftJob())
        let insert = try #require(agent.prepareSharedInsertion())
        try #require(agent.send([120]))
        try await verifyPastedBytes(Data([120]), at: bytes)
        try #require(watch() && !insert("stale"))
        try #require(agent.draftIssue(for: "Why?") == nil)
        #expect(agent.draftIssue(for: "\u{1b}") == .unsafe)
        let original = try #require(agent.process.foregroundJob())
        _ = agent.output.generation(for: nil)
        _ = agent.output.generation(for: original)
        #expect(!watch() && agent.watchDraftJob()?() == true)
        #expect(agent.process.sendCount == 1)
        agent.close()
        #expect(agent.watchDraftJob() == nil && !watch())
    }
}
