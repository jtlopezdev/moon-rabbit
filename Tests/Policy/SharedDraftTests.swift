// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MoonRabbit

struct SharedDraftTests {
    @Test
    func matchingRequiresTheReviewedSpellingAndEdit() {
        let text = SharedExcerpt(id: "MR12345678", text: "one\n🐇")
        let value = SharedDraft(excerpt: text, question: "é", revision: 2)
        #expect(value.prompt.utf8.elementsEqual(text.prompt(question: "é").utf8))
        #expect(value.matches(question: "é", revision: 2))
        #expect(!value.matches(question: "e\u{301}", revision: 2))
        #expect(!value.matches(question: "é", revision: 4))
    }

    @Test
    func readinessExplainsTheFirstUnmetCondition() {
        let issues: [DraftInsertionIssue?] = [
            .disconnected, .history, .unbracketed, .busy, .unfocused, nil,
        ]
        for (count, issue) in issues.enumerated() {
            let destination = DraftDestination(
                current: count > 0, live: count > 1, bracketed: count > 2, idle: count > 3,
                focused: count > 4)
            #expect(destination.issue == issue)
        }
        let messages = (issues.compactMap { $0 } + [.tooLarge, .unsafe]).map(\.message)
        #expect(Set(messages).count == 7 && !messages.contains(""))
        let labels = (issues.compactMap { $0 } + [.tooLarge, .unsafe]).map(\.shortMessage)
        #expect(Set(labels).count == 7 && !labels.contains(""))
    }

    @Test
    func wrappedPasteRejectsUnsafeAndOversizeTextWhole() {
        let expected = Array("\u{1b}[200~🐇\r\n\u{1b}[201~".utf8)
        let text = "🐇\r\n"
        let limit = expected.count
        #expect(DraftDestination.paste(text, controls: [], limit: limit) == .success(expected))
        #expect(DraftDestination.paste(text, controls: [], limit: limit - 1) == .failure(.tooLarge))
        #expect(DraftDestination.paste(text, controls: [], limit: 5) == .failure(.tooLarge))
        #expect(DraftDestination.paste(text, controls: [13], limit: limit) == .failure(.unsafe))
        #expect(DraftDestination.paste(text, controls: nil, limit: limit) == .failure(.unsafe))
        #expect(
            DraftDestination.paste("\u{1b}[201~", controls: [], limit: limit) == .failure(.unsafe))
        #expect(DraftDestination.paste("", controls: [], limit: limit) == .failure(.unsafe))
    }
}
