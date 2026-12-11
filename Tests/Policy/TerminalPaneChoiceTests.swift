// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MoonRabbit

struct TerminalPaneChoiceTests {
    @Test func ranksAttentionAndPreservesTabOrderWithinEachRank() {
        let regular = choice("Shell")
        let done = choice("Done", status: .resultReady)
        let first = choice("First", status: .needsInput)
        let second = choice("Second", status: .needsInput)

        #expect(
            TerminalPaneChoice.filter([regular, first, done, second], query: "  ")
                == [first, second, done, regular])
    }

    @Test func searchesAcrossTitleFolderPositionAndStatus() {
        let agent = TerminalPaneChoice(
            id: UUID(), title: "Café", folder: "~/worktrees/auth", position: "Left pane",
            status: .needsInput, canReveal: true, question: nil)
        let shell = choice("Shell")

        let matches = TerminalPaneChoice.filter([shell, agent], query: " cafe AUTH left input ")
        #expect(matches == [agent])
        #expect(TerminalPaneChoice.filter([shell, agent], query: "cafe result").isEmpty)
    }

    @Test func prefersAnAvailableResultAndKeepsTheCurrentSelectionByID() {
        let blocked = choice("Blocked", status: .needsInput, canReveal: false)
        let ready = choice("Ready", status: .resultReady)
        let open = choice("Open")

        #expect(TerminalPaneChoice.selection(in: [blocked, ready, open], keeping: nil) == 1)
        #expect(TerminalPaneChoice.selection(in: [ready, blocked, open], keeping: blocked.id) == 1)
        #expect(TerminalPaneChoice.selection(in: [blocked], keeping: open.id) == 0)
        #expect(TerminalPaneChoice.selection(in: [], keeping: ready.id) == nil)
    }

    private func choice(
        _ title: String, status: TerminalTabIndicator? = nil, canReveal: Bool = true
    ) -> TerminalPaneChoice {
        TerminalPaneChoice(
            id: UUID(), title: title, folder: nil, position: nil, status: status,
            canReveal: canReveal, question: nil)
    }
}
