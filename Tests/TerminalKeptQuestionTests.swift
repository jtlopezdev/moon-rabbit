// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: ["Keep Selection", "Keep Visible Text"])
    func askingFromKeepUsesOnlyTheSearchedPassage(_ command: String) async throws {
        try await withEvidenceSplit { split in
            let source = split.source
            let line = "R17 café 🐇 = 30"
            let original = "private A\n\(line)\nprivate B"
            let body = original.replacingOccurrences(of: "\n", with: "\r\n")
            try await split.displayEvidence(body, until: "private B")
            source.selectOccurrence(original)
            let kept = try split.keepOutput(command)
            defer { kept.close() }
            let range = try kept.choosePassage(line)
            try await split.displayEvidence("R18 PASS", until: "R18 PASS")
            source.setSelectedRange(NSRange(location: 0, length: 8))
            let draft = try split.askFromKeep(kept, shortcut: command == "Keep Selection")
            try split.verifyNarrowQuestion(draft, line: line)
            try split.checkKeptNavigation(kept, range: range, draft: draft)
        }
    }

    @Test(arguments: [false, true])
    func keepCannotLaunderSeparatePassages(originalGaps: Bool) async throws {
        try await verifySeparatePassages(originalGaps: originalGaps, shrink: false)
    }

    @Test
    func keptPassagesStaySeparateAfterMovingIntoHistory() async throws {
        try await verifySeparatePassages(originalGaps: true, shrink: true)
    }

    private func verifySeparatePassages(originalGaps: Bool, shrink: Bool) async throws {
        try await withEvidenceSplit { split in
            let text = split.source
            let output = "run A\r\nexit 1\r\nPRIVATE_482\r\nrun B\r\nexit 0"
            try await split.displayEvidence(output, until: "exit 0")
            let ranges = [NSRange(location: 0, length: 5), NSRange(location: 31, length: 6)]
                .map { NSValue(range: $0) }
            if originalGaps { text.setAccessibilitySelectedTextRanges(ranges) }
            if shrink {
                split.human.resize(columns: 40, rows: 1)
                try #require(text.selectedRanges.count == 1 && text.historySelections.count == 2)
            }
            let kept = try split.keepOutput(originalGaps ? "Keep Selection" : "Keep Visible Text")
            defer { kept.close() }
            let view = kept.reading.textView
            if originalGaps { view.selectAll(nil) } else { view.selectedRanges = ranges }
            try await split.verifyGaps(kept)
        }
    }
}

extension SharingSplit {
    fileprivate func verifyNarrowQuestion(_ draft: TerminalSelectionSharing, line: String) throws {
        try checkUndisclosed()
        try draft.requireKeptPrompt(line: line)
        #expect(source.selectedPlainText == "R18 PASS")
        #expect(controller.draftPairing?.recipient == nil)
        #expect(try control("Copy for Agent").isEnabled)
        #expect(panel == nil)
    }

    fileprivate func checkKeptNavigation(
        _ kept: TerminalReadingWindow, range: NSRange, draft: TerminalSelectionSharing
    ) throws {
        let text = kept.reading.textView
        #expect(text.selectedRange() == range)
        #expect(kept.reading.searchField.stringValue == draft.excerpt.text)
        text.setSelectedRange(NSRange(location: 0, length: 7))
        let action = try keptAction("Show in Kept Text", draft: draft)
        let menu = try #require(action.menu)
        menu.performActionForItem(at: menu.index(of: action))
        try #require(kept.firstResponder === text && text.selectedRange() == range)
        try #require((text.string as NSString).substring(with: range) == draft.excerpt.text)
        try checkUndisclosed()
        text.copy(nil)
        #expect(fixture.board.string(forType: .string) == draft.excerpt.text)
        #expect(kept.reading.searchField.stringValue == draft.excerpt.text)
        #expect(text.string.contains("private B"))
    }

    fileprivate func verifyGaps(_ kept: TerminalReadingWindow) async throws {
        let view = kept.reading.textView
        let before = view.selectedRanges
        try fixture.perform("Ask About Selection…")
        try #require(app.delegate.readers.drafts.isEmpty)
        try checkUndisclosed()
        try await waitFor("kept reading warning") { kept.attachedSheet?.isVisible == true }
        let message = try #require(kept.attachedSheet?.contentView)
        #expect(
            textValues(in: message).contains { $0.contains("continuous") && $0.contains("Copy") })
        try await dismissReadingWarning(kept, message: "Select One Passage")
        #expect(view.selectedRanges == before && kept.firstResponder === view)
        view.copy(nil)
        #expect(fixture.board.string(forType: .string) == "run A\nexit 0")
    }
}
