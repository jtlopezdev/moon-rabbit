// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [680, 760])
    func twoCitationsSurviveFourMoreUploadsAndACompactWindow(height: Int) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let run = LongDraft.upload
        let fixture = SelectionFixture(plan: try run.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        let draft = try await askAboutLog(run, in: split, height: CGFloat(height))
        let bytes = try await submitKeyboardReview(draft, in: split)
        try await showShortenedAnswer(draft, after: run, in: split)
        try rejectBareNumber(in: split)
        for line in [17, 24] {
            try await checkDelay(line, draft: draft, in: split)
            try await verifyPastedBytes(bytes, at: split.bytes)
        }
        try fixture.app.type("z", keyCode: UInt16(kVK_ANSI_Z), in: split.human.terminal)
        try await waitFor("the first key back at the same command") {
            split.human.terminal.string.contains("echo pending-z")
        }
        try await verifyPastedBytes(bytes, at: split.bytes)
        #expect(fixture.board.changeCount == split.changes)
    }

    private func showShortenedAnswer(
        _ draft: TerminalSelectionSharing, after run: LongDraft, in split: SharingSplit
    ) async throws {
        let id = draft.excerpt.id
        let reply = "Requested 25 s (\(id):17), observed 7 s (\(id):24)."
        let pane = split.recipient.terminal
        try await rerunLog(run, reply: reply + "\r\nRequest on line 17", in: split)
        try #require(run.later.split(separator: "\n").count == 120)
        try #require(pane.string.contains("HTTP 429  Retry-After: 25"))
        try captureReview(split.window, name: "burst-wide")
        split.window.setContentSize(NSSize(width: 1220, height: 448))
        split.window.contentView?.layoutSubtreeIfNeeded()
        try await waitFor("the compact viewport") {
            split.human.terminal.rows == 24 && pane.string.contains(reply)
        }
        try #require(!pane.string.contains("Retry-After: 25"))
        try #require(!split.human.terminal.string.contains("Retry-After: 25"))
        try #require(split.human.terminal.string.contains("Retry-After: 5"))
        try captureReview(split.window, name: "burst-compact")
    }

    private func rejectBareNumber(in split: SharingSplit) throws {
        let pane = split.recipient.terminal
        try #require(split.window.makeFirstResponder(pane))
        let bare = "line 17"
        pane.setSelectedRange((pane.string as NSString).range(of: bare))
        try #require(pane.accessibilitySelectedText() == bare)
        try #require(split.window.titlebar.ask?.title == "Ask")
        try #require(split.fixture.app.delegate.readers.resolve(bare) == nil)
        try #require(split.window.makeFirstResponder(split.human.terminal))
    }

    private func checkDelay(_ line: Int, draft: TerminalSelectionSharing, in split: SharingSplit)
        async throws
    {
        let pane = split.recipient.terminal
        let token = "\(draft.excerpt.id):\(line)"
        let reader = try #require(draft.reader)
        let rect = try visibleText(token, in: pane)
        try clickCitation(in: split, at: NSPoint(x: rect.midX, y: rect.midY))
        await drainTerminalCallbacks()
        let value = line == 17 ? "HTTP 429  Retry-After: 25" : "retry after 7 seconds"
        try #require(split.window.firstResponder === reader.textView)
        try #require(reader.textView.accessibilitySelectedText() == value)
        try captureReview(split.window, name: "burst-\(line)")
        _ = try visibleText(value, in: reader.textView)
        _ = try visibleText("Requested 25 s", in: pane)
        _ = try visibleText("observed 7 s", in: pane)
        _ = try visibleText(token, in: pane)
        try split.fixture.app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: reader.textView)
        try #require(split.window.firstResponder === split.human.terminal)
    }
}
