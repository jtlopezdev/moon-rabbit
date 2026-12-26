// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: SharingChange.allCases)
    func pairedConfirmationRechecksTheLiveJob(change: SharingChange) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(
            rawInputReader(in: home, bracketed: true), replacing: change == .replacement)
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        try await split.pair(ready: change == .replacement ? "first-ready" : "input-ready")
        let reader = try fixture.open("Ask About Selection…")
        let sends = split.human.process.sendCount
        let confirm = try split.review()
        try await change.apply(to: split, reader: reader)
        try split.checkUndisclosed()
        confirm.performClick(nil)
        try split.checkUndisclosed()
        try #require(split.human.process.sendCount == sends)
        try checkRejectedReview(change, split: split, reader: reader)
        try await checkAfterRecovery(change, split: split)
        #expect(split.human.process.sendCount == sends)
    }

    private func checkRejectedReview(
        _ change: SharingChange, split: SharingSplit, reader: TerminalReading
    ) throws {
        #expect(split.window.sharingSidebar?.panel?.approval == nil)
        #expect(reader.sharing?.stage.stringValue == "Preview")
        #expect(split.window.attachedSheet == nil)
        let expected: DraftInsertionIssue
        switch change {
        case .replacement:
            expected = .disconnected
            #expect(split.controller.draftPairing?.recipient == nil)
        case .history: expected = .history
        case .unbracketed: expected = .unbracketed
        case .busy: expected = .busy
        case .focus, .closedDraft: return
        }
        #expect(reader.status.stringValue == expected.message)
    }
}
