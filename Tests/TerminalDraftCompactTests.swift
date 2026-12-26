// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    private struct CompactLog {
        let run: LongDraft
        let claim: String
        let short: String

        static let status = Self(
            run: .suite, claim: "Expected 403, received 401", short: "16-17")

        static func traceback() -> Self {
            var lines = LongDraft.suite.lines
            lines[14] = "  File \"tests/test_retry.py\", line 10, in test_rate_limit"
            lines[15] = "    self.assertEqual(next_delay(2, 25), 25)"
            lines[16] = "    ~~~~~~~~~~~~~~~~^^^^^^^^^^^^^^^^^^^^^^^"
            lines[17] = "AssertionError: 7 != 25"
            lines[18] = ""
            lines[19] = String(repeating: "-", count: 70)
            lines[26] = "Ran 4 tests"
            let later = (lines.prefix(15) + ["Ran 4 tests", "", "OK"]).joined(separator: "\n")
            let run = LongDraft(
                title: "Retry tests", question: "Did it wait long enough?", lines: lines,
                later: later, latest: "Ran 4 tests\n\nOK")
            return Self(run: run, claim: "Expected 25, received 7", short: "18")
        }
    }

    @Test
    func aWrappedAssertionAndItsClaimFitTogetherAtFortyColumns() async throws {
        try await checkCompactLog(.status)
    }

    @Test
    func checkingAFailureKeepsTheExpressionAboveTheMarkerVisible() async throws {
        try await checkCompactLog(.traceback())
    }

    private func checkCompactLog(_ log: CompactLog) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = SelectionFixture(plan: try log.run.shell(in: home))
        defer { fixture.close() }
        let job = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let split = try SharingSplit(fixture, home: home, direction: .right, job: job)
        let draft = try await askAboutLog(log.run, in: split)
        let bytes = try await reviewAtFortyColumns(log.run, in: split, draft: draft)
        try await presentTestResult(log, in: split, draft: draft)
        for suffix in [log.short, "27", log.short, "16-18", "27", "16-18"] {
            try await checkWrappedAssertion(suffix, log: log, in: split, draft: draft)
            try await verifyPastedBytes(bytes, at: split.bytes)
        }
        try fixture.app.type("z", keyCode: UInt16(kVK_ANSI_Z), in: split.human.terminal)
        try await waitFor("the first key after checking the assertion") {
            split.human.terminal.string.contains("echo pending-z")
        }
        try await verifyPastedBytes(bytes, at: split.bytes)
        #expect(fixture.board.changeCount == split.changes)
        try await checkWrappedAssertion(
            log.short, log: log, in: split, draft: draft, copyTo: fixture.board)
        try await verifyPastedBytes(bytes, at: split.bytes)
    }

    private func reviewAtFortyColumns(
        _ run: LongDraft, in split: SharingSplit, draft: TerminalSelectionSharing
    ) async throws -> Data {
        split.window.setContentSize(NSSize(width: 720, height: 482))
        split.window.contentView?.layoutSubtreeIfNeeded()
        try await waitFor("a 40-column recipient") { split.recipient.terminal.columns == 40 }
        try inspectTestQuestion(run, in: split, draft: draft, editing: true)
        return try await submitKeyboardReview(draft, in: split) {
            try inspectTestQuestion(run, in: split, draft: draft, editing: false)
        }
    }

    private func inspectTestQuestion(
        _ run: LongDraft, in split: SharingSplit, draft: TerminalSelectionSharing, editing: Bool
    ) throws {
        split.window.contentView?.layoutSubtreeIfNeeded()
        let field = draft.question
        try #require(split.window.frame.size == NSSize(width: 720, height: 482))
        try #require((field.currentEditor() != nil) == editing)
        try #require(field.stringValue == run.question)
        let cell = try #require(field.cell)
        var limit = field.bounds
        limit.size.height = 10_000
        let need = cell.cellSize(forBounds: limit)
        let stage = editing ? "question" : "confirmation"
        try captureReview(split.window, name: "\(run.title)-\(stage)")
        #expect(field.frame.height >= need.height, "\(stage) \(field.frame) needs \(need)")
        #expect(!split.recipient.terminal.isHiddenOrHasHiddenAncestor)
        #expect(split.recipient.terminal.rows >= 5)
    }

    private func presentTestResult(
        _ log: CompactLog, in split: SharingSplit, draft: TerminalSelectionSharing
    )
        async throws
    {
        let pane = split.human.terminal
        try #require(split.window.makeFirstResponder(pane))
        pane.sendText("rerun | /usr/bin/sed -n '16,18p'\recho pending-")
        try await waitFor("a newer test result") {
            pane.string.contains(log.run.latest) && pane.string.contains("echo pending-")
        }
        let id = draft.excerpt.id
        let answer =
            "Test failed.\r\n\(log.claim)\r\n(\(id):16-18).\r\n(\(id):27)."
            + "\r\n(\(id):\(log.short))."
        let screen = "\u{1b}[2J\u{1b}[14;1H\(answer)\u{1b}[22;1HFollow-up> "
        try await split.recipient.presentUpdate(screen)
        try #require(split.window.firstResponder === pane)
    }

    private func checkWrappedAssertion(
        _ suffix: String, log: CompactLog, in split: SharingSplit, draft: TerminalSelectionSharing,
        copyTo board: NSPasteboard? = nil
    ) async throws {
        let pane = split.recipient.terminal
        let token = "\(draft.excerpt.id):\(suffix)"
        let address = try #require(draft.excerpt.resolve(token))
        let text = try #require(draft.reader?.textView)
        let rect = try visibleText("(\(token))", in: pane)
        try clickCitation(in: split, at: NSPoint(x: rect.midX, y: rect.midY))
        try #require(split.window.firstResponder === text)
        try #require(text.selectedRange() == address.range)
        try assertVisibleGlyphs(address.range, in: text)
        await drainTerminalCallbacks()
        let label = try #require(draft.reader?.status)
        if suffix == "16-18" { try expectCheckedLineContrast(label) }
        try captureReview(split.window, name: "\(log.run.title)-\(suffix)")
        try checkContext(log, address: address, draft: draft, text: text, copyTo: board)
        _ = try visibleText(log.claim, in: pane)
        _ = try visibleText("(\(token))", in: pane)
        try split.fixture.app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: text)
        try #require(split.window.firstResponder === split.human.terminal)
    }

    private func checkContext(
        _ log: CompactLog, address: SharedCitation, draft: TerminalSelectionSharing,
        text: NSTextView, copyTo board: NSPasteboard?
    ) throws {
        let saved = (draft.excerpt.text as NSString).substring(with: address.range)
        try #require(text.accessibilitySelectedText() == saved)
        try assertVisibleGlyphs(address.range, in: text)
        guard address.token == "\(draft.excerpt.id):\(log.short)" else { return }
        for line in log.run.lines[15...17] { _ = try visibleText(line, in: text) }
        guard let board else { return }
        text.copy(nil)
        #expect(board.string(forType: .string) == saved)
    }
}
