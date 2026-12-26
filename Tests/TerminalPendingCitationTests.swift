// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    enum IncomingCitationChange: CaseIterable {
        case timer, moved, replaced, rewritten

        func update(for id: String) -> String {
            switch self {
            case .timer: "\rTime 2"
            case .moved: "\u{1b}[H\u{1b}[2K  (\(id):2)."
            case .replaced: "\u{1b}[H(\(id):1)."
            case .rewritten: "\u{1b}[H(\(id):2)."
            }
        }
    }

    @Test(arguments: IncomingCitationChange.allCases)
    func selectionBegunDuringAPendingUpdateChecksTheUnchangedRow(_ change: IncomingCitationChange)
        async throws
    {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let reader = try fixture.shareAndResume()
        let id = try #require(reader.sharing?.excerpt.id)
        let token = "(\(id):2)."
        let view = session.terminal
        try await session.presentUpdate("\u{1b}[2J\u{1b}[H\(token)\r\nTime 1")
        let before = fixture.board.changeCount
        let button = try #require((view.window as? TerminalWindow)?.titlebar.ask)
        session.dataReceived(slice: Array(change.update(for: id).utf8)[...])
        session.dataReceived(slice: Array("\u{1b}[?25l".utf8)[...])
        view.setSelectedRange((view.string as NSString).range(of: token))
        try #require(
            view.displayedRevision != session.liveRevision && button.title == "Show line 2")
        try #require(button.accessibilityPerformPress() == (change == .timer))
        try checkPendingResult(change, reader, session)
        await drainTerminalCallbacks()
        try checkPendingResult(change, reader, session)
        #expect(
            fixture.board.changeCount == before && fixture.app.delegate.readers.drafts == [reader])
    }

    private func checkPendingResult(
        _ change: IncomingCitationChange, _ reader: TerminalReading, _ session: PrismSession
    ) throws {
        let view = session.terminal
        if change == .timer {
            try #require(view.window?.firstResponder === reader.textView)
            try #require(reader.textView.accessibilitySelectedText() == "retry later")
        } else {
            try #require(!reader.hasTextSelection && view.window?.firstResponder === view)
        }
        try #require(session.process.sendCount == 0)
    }
}

extension TerminalWindowTests {
    @Test(arguments: [false, true], [false, true])
    func pendingRangeChecksBothPrintedRows(soft: Bool, rewritten: Bool) async throws {
        let fixture = SelectionFixture()
        defer { fixture.close() }
        let session = try await fixture.ready()
        let reader = try fixture.shareAndResume()
        let view = session.terminal
        let id = try #require(reader.sharing?.excerpt.id)
        let prefix = "\(id):1-"
        let pad = soft ? String(repeating: " ", count: view.columns - prefix.count) : ""
        let printed = prefix + (soft ? "2" : "\r\n  2")
        let text = "\u{1b}[H\u{1b}[2Jheader\r\n\(pad)\(printed)\r\nTimer 1"
        try await session.presentUpdate(text)
        let token = prefix + (soft ? "\n2" : "\n  2")
        let range = (view.string as NSString).range(of: token)
        try #require(range.location != NSNotFound)
        let update = rewritten ? "\u{1b}[3;\(soft ? 1 : 3)H2" : "\rTimer 2"
        session.dataReceived(slice: Array(update.utf8)[...])
        view.setSelectedRange(range)
        try #require(view.accessibilitySelectedText() == (soft ? printed : token))
        try checkPendingRange(in: view, reader: reader, rewritten: rewritten)
        await drainTerminalCallbacks()
        try #require(
            session.process.sendCount == 0 && fixture.app.delegate.readers.drafts == [reader])
    }

    private func checkPendingRange(
        in view: PrismTerminalView, reader: TerminalReading, rewritten: Bool
    ) throws {
        let button = try #require((view.window as? TerminalWindow)?.titlebar.ask)
        try #require(button.title == "Show lines 1–2")
        try #require(button.accessibilityPerformPress() == !rewritten)
        if rewritten {
            #expect(view.window?.firstResponder === view && !reader.hasTextSelection)
        } else {
            #expect(view.window?.firstResponder === reader.textView)
            #expect(reader.textView.accessibilitySelectedText() == "Café 🐇\nretry later")
        }
    }
}
