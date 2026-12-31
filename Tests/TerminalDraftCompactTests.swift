// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    struct CompactLog: CustomTestStringConvertible {
        var testDescription: String { run.title }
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

    func inspectTestQuestion(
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
        #expect(!split.destination.isHiddenOrHasHiddenAncestor)
        #expect(split.destination.rows >= 5)
    }

    func presentTestResult(
        _ log: CompactLog, in split: SharingSplit, draft: TerminalSelectionSharing
    )
        async throws
    {
        let pane = split.source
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

    func checkContext(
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
