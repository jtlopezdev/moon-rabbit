// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: ["Ask", "Ask About Selection…", "Share Selection…", "shortcut", "context"])
    func separateSelectionsCannotInventASuccessfulRun(action: String) async throws {
        try await withEvidenceSplit { split in
            let view = split.human.terminal
            try await split.displayEvidence(
                "run A\r\nexit 1\r\nPRIVATE_482\r\nrun B\r\nexit 0", until: "exit 0")
            let ranges = [NSRange(location: 0, length: 5), NSRange(location: 31, length: 6)]
                .map { NSValue(range: $0) }
            view.setAccessibilitySelectedTextRanges(ranges)
            try #require(view.accessibilitySelectedTextRanges() == ranges)
            try #require(view.selectedPlainText == "run A\nexit 0")
            try await checkPassageWarning(action, in: split)
            try #require(split.window.firstResponder === view)
            try #require(view.accessibilitySelectedTextRanges() == ranges)
            try split.checkUndisclosed()
            view.copy(nil)
            #expect(split.fixture.board.string(forType: .string) == "run A\nexit 0")
        }
    }

    private func checkPassageWarning(_ action: String, in split: SharingSplit) async throws {
        let sends = split.human.process.sendCount
        switch action {
        case "Ask":
            try split.fixture.app.pressSelectionButton("Ask", in: split.window)
        case "shortcut":
            try split.fixture.app.press(
                "A", keyCode: UInt16(kVK_ANSI_A), in: split.window, modifiers: [.command, .shift])
        case "context":
            let menu = try selectionContextMenu(split.human.terminal)
            let share = try #require(menu.item(withTitle: "Share Selection…"))
            menu.performActionForItem(at: menu.index(of: share))
        default: try split.fixture.perform(action)
        }
        try #require(split.fixture.app.delegate.readers.drafts.isEmpty)
        try #require(split.human.process.sendCount == sends)
        try split.checkUndisclosed()
        try await waitFor("a message about separate selections") {
            split.window.attachedSheet?.isVisible == true
        }
        let message = try #require(split.window.attachedSheet?.contentView)
        #expect(
            textValues(in: message).contains {
                $0.contains("continuous passage") && $0.contains("Copy")
            })
        try await dismissReadingWarning(split.window, message: "Select One Passage")
    }

    @Test
    func onePassageKeepsItsTwoAdjacentLines() async throws {
        try await withEvidenceSplit { split in
            let text = "run A\nexit 0"
            try await split.displayEvidence("run A\r\nexit 0\r\nPRIVATE_482", until: "PRIVATE_482")
            let view = split.human.terminal
            view.setAccessibilitySelectedTextRanges([
                NSValue(range: NSRange(location: 0, length: 12))
            ])
            try #require(view.selectedPlainText == text)
            try split.fixture.app.pressSelectionButton("Ask", in: split.window)
            let draft = try #require(split.fixture.app.delegate.readers.drafts.last?.sharing)
            #expect(draft.excerpt.text == text)
            #expect(!draft.prompt.contains("PRIVATE_"))
            let citation = draft.excerpt.id + ":1-2"
            #expect(draft.excerpt.resolve(citation)?.range == NSRange(location: 0, length: 12))
            try split.checkUndisclosed()
        }
    }
}
