// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: ["Keep Selection", "Keep Visible Text"])
    func askingFromKeepUsesOnlyTheSearchedPassage(_ command: String) async throws {
        try await withEvidenceSplit { split in
            let source = split.human.terminal
            let line = "R17 café 🐇 = 30"
            let original = "private A\n\(line)\nprivate B"
            let body = original.replacingOccurrences(of: "\n", with: "\r\n")
            try await split.displayEvidence(body, until: "private B")
            source.setSelectedRange((source.string as NSString).range(of: original))
            let kept = try split.keepOutput(command)
            defer { kept.close() }
            let range = try kept.choosePassage(line)
            try await split.displayEvidence("R18 PASS", until: "R18 PASS")
            source.setSelectedRange(NSRange(location: 0, length: 8))
            let draft = try split.askFromKeep(kept, shortcut: command == "Keep Selection")
            try verifyNarrowQuestion(draft, in: split, line: line)
            try checkKeptNavigation(kept, range: range, draft: draft, in: split)
        }
    }

    private func verifyNarrowQuestion(
        _ draft: TerminalSelectionSharing, in split: SharingSplit, line: String
    ) throws {
        try split.checkUndisclosed()
        #expect(draft.excerpt.text.utf8.elementsEqual(line.utf8))
        #expect(draft.excerpt.lineCount == 1)
        #expect(draft.prompt.contains(line))
        #expect(!draft.prompt.contains("private") && !draft.prompt.contains("R18"))
        #expect(split.human.terminal.selectedPlainText == "R18 PASS")
        #expect(split.controller.draftPairing?.recipient == nil)
        #expect(try split.control("Copy for Agent").isEnabled)
        #expect(split.window.sharingSidebar?.panel == nil)
    }

    private func checkKeptNavigation(
        _ kept: TerminalReadingWindow, range: NSRange, draft: TerminalSelectionSharing,
        in split: SharingSplit
    ) throws {
        let text = kept.reading.textView
        #expect(text.selectedRange() == range)
        #expect(kept.reading.searchField.stringValue == draft.excerpt.text)
        text.setSelectedRange(NSRange(location: 0, length: 7))
        let action = try split.keptAction("Show in Kept Text", draft: draft)
        let menu = try #require(action.menu)
        menu.performActionForItem(at: menu.index(of: action))
        try #require(kept.firstResponder === text && text.selectedRange() == range)
        try #require((text.string as NSString).substring(with: range) == draft.excerpt.text)
        try split.checkUndisclosed()
        text.copy(nil)
        #expect(split.fixture.board.string(forType: .string) == draft.excerpt.text)
        #expect(kept.reading.searchField.stringValue == draft.excerpt.text)
        #expect(text.string.contains("private B"))
    }

    @Test(arguments: [false, true])
    func keepCannotLaunderSeparatePassages(originalGaps: Bool) async throws {
        try await withEvidenceSplit { split in
            let text = split.human.terminal
            let output = "run A\r\nexit 1\r\nPRIVATE_482\r\nrun B\r\nexit 0"
            try await split.displayEvidence(output, until: "exit 0")
            let ranges = [NSRange(location: 0, length: 5), NSRange(location: 31, length: 6)]
                .map { NSValue(range: $0) }
            if originalGaps { text.setAccessibilitySelectedTextRanges(ranges) }
            let kept = try split.keepOutput(originalGaps ? "Keep Selection" : "Keep Visible Text")
            defer { kept.close() }
            let view = kept.reading.textView
            if originalGaps { view.selectAll(nil) } else { view.selectedRanges = ranges }
            try await verifyGaps(kept, in: split)
        }
    }

    private func verifyGaps(_ kept: TerminalReadingWindow, in split: SharingSplit) async throws {
        let view = kept.reading.textView
        let before = view.selectedRanges
        try split.fixture.perform("Ask About Selection…")
        try #require(split.fixture.app.delegate.readers.drafts.isEmpty)
        try split.checkUndisclosed()
        try await waitFor("kept reading warning") { kept.attachedSheet?.isVisible == true }
        let message = try #require(kept.attachedSheet?.contentView)
        #expect(
            textValues(in: message).contains { $0.contains("continuous") && $0.contains("Copy") })
        try await dismissReadingWarning(kept, message: "Select One Passage")
        #expect(view.selectedRanges == before && kept.firstResponder === view)
        view.copy(nil)
        #expect(split.fixture.board.string(forType: .string) == "run A\nexit 0")
    }
}
