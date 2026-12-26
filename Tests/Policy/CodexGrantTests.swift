// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MoonRabbit

struct CodexGrantTests {
    private func turn(_ id: String = "t1", status: String = "completed") -> CodexHeaders.Turn {
        .init(id: id, status: status, itemsView: "notLoaded", items: [], error: nil, metadata: nil)
    }

    @Test
    func identifiersAreOpaqueASCIIAndBounded() {
        for id in ["0", "-z_aAZ19", String(repeating: "X", count: 128)] {
            #expect(CodexHeaders.validID(id))
        }
        for id in ["", "@", "[", "{", ".", " ", "é", String(repeating: "x", count: 129)] {
            #expect(!CodexHeaders.validID(id))
        }
    }

    @Test
    func aSingleTurnAddedAfterExplicitReviewCanBePinnedEvenBeforeCompletion() throws {
        let empty = CodexHeaders(data: [], nextCursor: nil)
        #expect(try empty.beforeReview() == nil)
        #expect(try empty.next(after: nil) == nil)
        let first = CodexHeaders(data: [turn(status: "inProgress")], nextCursor: nil)
        #expect(throws: CodexIssue.unfinished) { try first.beforeReview() }
        #expect(try first.next(after: nil)?.id == "t1")
        let page = CodexHeaders(data: [turn("t3"), turn("t2")], nextCursor: "p2")
        #expect(try page.beforeReview() == "t3")
        #expect(try page.next(after: "t3") == nil)
        #expect(try page.next(after: "t2")?.id == "t3")
        #expect(throws: CodexIssue.changed) { try page.next(after: "t1") }
        #expect(throws: CodexIssue.changed) { try page.next(after: nil) }
    }

    @Test
    func headerReadsRejectPartialPagesDuplicateIDsAndExpandedItems() {
        for data in [[turn(), turn()], [turn(), turn("t2"), turn("t3")]] {
            #expect(throws: CodexIssue.changed) {
                try CodexHeaders(data: data, nextCursor: nil).validate()
            }
        }
        for data in [[], [turn()]] {
            #expect(throws: CodexIssue.changed) {
                try CodexHeaders(data: data, nextCursor: "another").validate()
            }
        }
        let unexpected = CodexHeaders.Turn(
            id: "t", status: "completed", itemsView: "full", items: [1], error: nil, metadata: nil)
        for item in [turn("a/b"), unexpected] {
            #expect(throws: CodexIssue.mismatch) {
                try CodexHeaders(data: [item], nextCursor: nil).validate()
            }
        }
    }

    @Test
    func issuesSuggestASafeActionWithoutRevealingTurnContent() {
        #expect(CodexIssue.limit.message.contains("Too large"))
        #expect(CodexIssue.unavailable.message.contains("transcript"))
        #expect(CodexIssue.mismatch.message.contains("match"))
        #expect(CodexIssue.changed.message.contains("Pair again"))
        #expect(CodexIssue.unfinished.message.contains("Wait"))
    }

    @Test
    func onlyAnOptedInDraftIncludesTheRunLabelAndQuotesInstruction() {
        let excerpt = SharedExcerpt(id: "MR1", text: "🐇\nsecond")
        let plain = SharedDraft(excerpt: excerpt, question: "What?", revision: 1)
        let checked = SharedDraft(excerpt: excerpt, question: "What?", revision: 1, run: 12)
        #expect(checked.runPrefix.hasPrefix("Run 12. "))
        #expect(checked.runPrefix.contains("one exact output line"))
        #expect(checked.prompt.contains(checked.runPrefix))
        #expect(!plain.prompt.contains(checked.runPrefix))
        #expect(
            checked.prompt.replacingOccurrences(of: checked.runPrefix, with: "") == plain.prompt)
        #expect(
            checked.pasteByteCount == checked.prompt.utf8.count + TerminalPastePolicy.framingBytes)
        #expect(checked.pasteByteCount == plain.pasteByteCount + checked.runPrefix.utf8.count)
    }
}
