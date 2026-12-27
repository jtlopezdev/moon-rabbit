// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: ["Keep Selection", "Share Selection…", "Ask About Selection…"])
    func terminalPassageCannotEndHalfwayThroughAnEmoji(_ command: String) async throws {
        try await withEvidenceSplit { split in
            let line = "run 7 🐇"
            try await split.displayEvidence(line, until: line)
            let view = split.human.terminal
            let range = NSRange(location: 0, length: line.utf16.count - 1)
            view.setAccessibilitySelectedTextRange(range)
            try #require(view.selectedRange() == range)
            let readers = split.fixture.app.delegate.readers
            try split.fixture.perform(command)
            try #require(readers.drafts.isEmpty && readers.windows.isEmpty)
            try await verifyPartialCharacter(
                in: split.window, view: view, range: range, split: split)
        }
    }

    @Test
    func keptPassageCannotSilentlyLosePartOfAnEmoji() async throws {
        try await withEvidenceSplit { split in
            let line = "run 7 🐇"
            try await split.displayEvidence(line, until: line)
            let kept = try split.keepOutput()
            defer { kept.close() }
            try await checkEmoji(in: kept, line: line, split: split)
            _ = try kept.choosePassage(line)
            let draft = try split.askFromKeep(kept)
            #expect(draft.excerpt.text.utf8.elementsEqual(line.utf8))
        }
    }

    private func checkEmoji(in kept: TerminalReadingWindow, line: String, split: SharingSplit)
        async throws
    {
        let view = kept.reading.textView
        let range = NSRange(location: 0, length: line.utf16.count - 1)
        view.setAccessibilitySelectedTextRange(range)
        try #require(view.selectedRange() == range)
        try split.fixture.perform("Ask About Selection…")
        try #require(split.fixture.app.delegate.readers.drafts.isEmpty)
        try await verifyPartialCharacter(in: kept, view: view, range: range, split: split)
    }

    private func verifyPartialCharacter(
        in window: NSWindow, view: NSTextView, range: NSRange, split: SharingSplit
    ) async throws {
        try split.checkUndisclosed()
        try await dismissReadingWarning(window, message: "whole characters")
        #expect(view.selectedRange() == range)
        #expect(window.firstResponder === view)
        try split.checkUndisclosed()
    }
}
