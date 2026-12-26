// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func aWrappedAssertionAndItsClaimFitTogetherAtFortyColumns() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try LongDraft.suite.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        let draft = try await askAboutLog(.suite, in: split)
        split.window.setContentSize(NSSize(width: 720, height: 482))
        split.window.contentView?.layoutSubtreeIfNeeded()
        try await waitFor("a 40-column recipient") { split.recipient.terminal.columns == 40 }
        try inspectTestQuestion(in: split, draft: draft, editing: true)
        let bytes = try await submitKeyboardReview(draft, in: split) {
            try inspectTestQuestion(in: split, draft: draft, editing: false)
        }
        try await presentTestResult(in: split, draft: draft)
        for suffix in ["16-17", "27", "16-17", "16-18", "27", "16-18"] {
            try await checkWrappedAssertion(suffix, in: split, draft: draft)
            try await verifyPastedBytes(bytes, at: split.bytes)
        }
        try fixture.app.type("z", keyCode: UInt16(kVK_ANSI_Z), in: split.human.terminal)
        try await waitFor("the first key after checking the assertion") {
            split.human.terminal.string.contains("echo pending-z")
        }
        try await verifyPastedBytes(bytes, at: split.bytes)
        #expect(fixture.board.changeCount == split.changes)
    }

    private func inspectTestQuestion(
        in split: SharingSplit, draft: TerminalSelectionSharing, editing: Bool
    ) throws {
        split.window.contentView?.layoutSubtreeIfNeeded()
        let field = draft.question
        try #require(split.window.frame.size == NSSize(width: 720, height: 482))
        try #require((field.currentEditor() != nil) == editing)
        try #require(field.stringValue == LongDraft.suite.question)
        let cell = try #require(field.cell)
        var limit = field.bounds
        limit.size.height = 10_000
        let need = cell.cellSize(forBounds: limit)
        let stage = editing ? "question" : "confirmation"
        try captureReview(split.window, name: "compact-\(stage)")
        #expect(field.frame.height >= need.height, "\(stage) \(field.frame) needs \(need)")
        #expect(!split.recipient.terminal.isHiddenOrHasHiddenAncestor)
        #expect(split.recipient.terminal.rows >= 5)
    }

    private func presentTestResult(in split: SharingSplit, draft: TerminalSelectionSharing)
        async throws
    {
        let pane = split.human.terminal
        try #require(split.window.makeFirstResponder(pane))
        pane.sendText("rerun | /usr/bin/sed -n '16,18p'\recho pending-")
        try await waitFor("a new assertion with the wrong status") {
            pane.string.contains("got 500") && pane.string.contains("echo pending-")
        }
        let id = draft.excerpt.id
        let answer =
            "testDenied failed.\r\nExpected 403, received 401\r\n(\(id):16-18). 9 tests ran\r\n(\(id):27)."
            + "\r\n(\(id):16-17)."
        let screen = "\u{1b}[2J\u{1b}[14;1H\(answer)\u{1b}[22;1HFollow-up> "
        try await split.recipient.presentUpdate(screen)
        try #require(split.window.firstResponder === pane)
    }

    private func checkWrappedAssertion(
        _ suffix: String, in split: SharingSplit, draft: TerminalSelectionSharing
    ) async throws {
        let pane = split.recipient.terminal
        let token = "\(draft.excerpt.id):\(suffix)"
        let address = try #require(draft.excerpt.resolve(token))
        let text = try #require(draft.reader?.textView)
        let rect = try visibleText(token, in: pane)
        try clickCitation(in: split, at: NSPoint(x: rect.midX, y: rect.midY))
        try #require(split.window.firstResponder === text)
        try #require(text.selectedRange() == address.range)
        try assertVisibleGlyphs(address.range, in: text)
        await drainTerminalCallbacks()
        try captureReview(split.window, name: "compact-\(suffix)")
        let saved = (draft.excerpt.text as NSString).substring(with: address.range)
        try #require(text.accessibilitySelectedText() == saved)
        try assertVisibleGlyphs(address.range, in: text)
        if suffix == "16-17" {
            #expect(!saved.contains("expected 403"))
            _ = try visibleText(LongDraft.suite.lines[17], in: text)
        }
        _ = try visibleText("Expected 403, received 401", in: pane)
        _ = try visibleText(token, in: pane)
        try split.fixture.app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: text)
        try #require(split.window.firstResponder === split.human.terminal)
    }
}
