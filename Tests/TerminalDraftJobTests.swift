// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func draftJobSurvivesTypingButExpiresAfterAnInterveningJob() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let plan = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let fixture = SelectionFixture(plan: plan)
        defer { fixture.close() }
        let agent = try await fixture.ready("input-ready")
        let watch = try #require(agent.watchDraftJob())
        let insert = try #require(agent.prepareSharedInsertion())
        try #require(agent.send([120]))
        try await verifyPastedBytes(Data([120]), at: home.appending(path: "bytes"))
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

    @Test
    func editedQuestionExpiresAManualInsertionEvenAfterUndo() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let plan = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let fixture = SelectionFixture(plan: plan)
        defer { fixture.close() }
        let agent = try await fixture.ready("input-ready")
        let reading = try fixture.shareAndResume()
        let stale = try #require(try fixture.insertionMenu().items.first)
        try #require(stale.isEnabled)
        let draft = try #require(reading.sharing)
        let original = draft.snapshot
        draft.question.selectText(nil)
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        editor.insertText("X", replacementRange: editor.selectedRange())
        editor.deleteBackward(nil)
        try #require(draft.question.stringValue.isEmpty && !draft.matches(original))
        try #require(agent.terminal.window?.makeFirstResponder(agent.terminal) == true)
        #expect(!fixture.app.delegate.validateMenuItem(stale))
        fixture.app.delegate.insertSharedSelection(stale)
        #expect(agent.process.sendCount == 0)
        #expect(try Data(contentsOf: home.appending(path: "bytes")).isEmpty)
    }
}
