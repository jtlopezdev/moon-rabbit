// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

enum SharingChange: CaseIterable {
    case replacement, focus, closedDraft, history, unbracketed, busy

    @MainActor
    func apply(to split: SharingSplit, reader: TerminalReadingWindow) async throws {
        let agent = split.recipient
        switch self {
        case .replacement:
            let original = try #require(agent.process.foregroundJob())
            try Data().write(to: split.home.appending(path: "advance"))
            try await waitFor("replacement with the same job group") {
                agent.terminal.string.contains("input-ready")
            }
            try #require(agent.process.foregroundJob() == original)
        case .focus: split.controller.focusOtherPane()
        case .closedDraft: reader.close()
        case .history, .unbracketed: try changeDisplay(agent)
        case .busy: try #require(agent.writer.admit([97]))
        }
    }

    @MainActor
    private func changeDisplay(_ agent: PrismSession) throws {
        if self == .history {
            let rows = String(repeating: "output\r\n", count: agent.terminal.rows + 1)
            agent.dataReceived(slice: Array(rows.utf8)[...])
            agent.scroll(by: 1)
            try #require(agent.isScrolledBack)
        } else {
            agent.dataReceived(slice: Array("\u{1b}[?2004l".utf8)[...])
            try #require(!agent.bracketedPaste)
        }
    }

    @MainActor
    func restore(_ split: SharingSplit) throws {
        let agent = split.recipient
        try #require(split.window.makeFirstResponder(agent.view))
        agent.scroll(by: .min)
        agent.dataReceived(slice: Array("\u{1b}[?2004h".utf8)[...])
        try #require(agent.bracketedPaste && !agent.isScrolledBack)
    }
}

extension TerminalWindowTests {
    @Test(arguments: SharingChange.allCases)
    func sharingMenuRejectsChangesBeforeDispatch(change: SharingChange) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try SharingSplit.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(
            rawInputReader(in: home, bracketed: true), replacing: change == .replacement)
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        try await split.begin(ready: change == .replacement ? "first-ready" : "input-ready")
        let reader = try fixture.open("Share Selection…")
        try #require(split.window.makeFirstResponder(split.recipient.view))
        let menu = try fixture.insertionMenu()
        try #require(menu.items.first?.isEnabled == true)
        let sends = split.human.process.sendCount
        try await change.apply(to: split, reader: reader)
        try split.checkUndisclosed()
        menu.performActionForItem(at: 0)
        try split.checkUndisclosed()
        try #require(split.human.process.sendCount == sends)
        try await checkAfterRecovery(change, split: split)
        #expect(split.human.process.sendCount == sends)
    }

    private func checkAfterRecovery(_ change: SharingChange, split: SharingSplit) async throws {
        if split.window.attachedSheet != nil {
            try await dismissReadingWarning(
                split.window, message: "Couldn’t Insert Shared Selection")
        }
        if change == .busy {
            // The next decoder event can pump the pending writer, so account for
            // the previously admitted byte separately from the rejected paste.
            split.recipient.writer.drain()
            try await verifyPastedBytes(Data("a".utf8), at: split.bytes)
        }
        try change.restore(split)
        await drainTerminalCallbacks()
        let prior = change == .busy ? "a" : ""
        try #require(split.recipient.process.sendCount == prior.utf8.count)
        try #require(try Data(contentsOf: split.bytes) == Data(prior.utf8))
        try #require(split.fixture.board.changeCount == split.changes)
        // A sentinel after recovery makes a delayed write or a queued retry observable.
        try #require(split.recipient.send([120]))
        let expected = Data((prior + "x").utf8)
        try await verifyPastedBytes(expected, at: split.bytes)
        #expect(try Data(contentsOf: split.input) == Data(SharingSplit.command.utf8))
        #expect(split.fixture.board.changeCount == split.changes)
    }
}
