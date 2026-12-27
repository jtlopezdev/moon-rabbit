// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func reviewExplainsTheCheckedPasteLimitBeforeReadingTheThread() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let draft = try pair.ask()
        let editor = try #require(draft.question.currentEditor() as? NSTextView)
        let review = try #require(draft.actions.buttons.first)
        let boundary = pair.trace
        editor.insertText("x", replacementRange: editor.selectedRange())
        let padding = String(repeating: "x", count: 16_384 - draft.snapshot.pasteByteCount)
        editor.insertText(padding, replacementRange: editor.selectedRange())
        try #require(draft.snapshot.pasteByteCount == 16_384 && review.isEnabled)
        editor.insertText("x", replacementRange: editor.selectedRange())
        #expect(!review.isEnabled && review.toolTip == DraftInsertionIssue.overCheckLimit.message)
        #expect(draft.reader?.status.stringValue == DraftInsertionIssue.overCheckLimit.message)
        #expect(draft.actions.buttons.last?.isEnabled == true)
        try pair.app.type("\r", keyCode: UInt16(kVK_Return), in: editor)
        try #require(pair.window.firstResponder === editor && pair.panel?.approval == nil)
        try #require(pair.trace == boundary && pair.panel?.preflight == nil)
        editor.deleteBackward(nil)
        #expect(review.isEnabled && draft.reader?.status.isHidden == true)
        try await pair.verifyInput()
    }

    @Test
    func aPendingOrFullReviewCanNeverSilentlyDiscardThePreviousCheck() async throws {
        let pair = try makeCodexPair()
        defer { pair.close() }
        try await pair.pair()
        let draft = try pair.ask()
        try await pair.paste(draft, "Again?")
        try await pair.refuseReview(draft, reason: .unsubmitted)
        try pair.press("Show Terminal")
        try #require(pair.window.firstResponder === pair.client?.terminal)
        try await pair.submit()
        for _ in 2...16 {
            try await pair.paste(draft, "Again?")
            try await pair.submit()
        }
        let last = try #require(pair.panel?.checkedPaste)
        try #require(last.codexGrant?.turn == "turn-16")
        try await pair.refuseReview(draft, reason: .full)
        try #require(pair.panel?.checkedPaste === last && pair.requests.isEmpty)
        draft.reader?.close()
        #expect(last.codexGrant == nil)
        let fresh = try pair.ask()
        try await pair.paste(fresh, "Another?")
        try await pair.submit()
        #expect(pair.panel?.checkedPaste?.name == "Run 17")
    }
}

extension CodexPairFixture {
    func refuseReview(_ draft: TerminalSelectionSharing, reason: EvidenceIssue) async throws {
        let before = trace
        try press("Show Draft")
        try press("Review Draft")
        try await waitFor("the reason that review cannot proceed") {
            draft.reader?.status.stringValue == reason.message(for: "Codex")
        }
        try #require(panel?.approval == nil && panel?.preflight == nil)
        #expect(trace == before && draft.lastQueued != nil)
        try await verifyInput()
    }
}
