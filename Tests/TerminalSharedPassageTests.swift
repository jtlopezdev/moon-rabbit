// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: ["Ask", "Ask About Selection…", "Share Selection…", "shortcut", "context"])
    func separateSelectionsCannotInventASuccessfulRun(action: String) async throws {
        try await withEvidenceSplit { split in
            let view = split.source
            try await split.displayEvidence(
                "run A\r\nexit 1\r\nPRIVATE_482\r\nrun B\r\nexit 0", until: "exit 0")
            let ranges = [NSRange(location: 0, length: 5), NSRange(location: 31, length: 6)]
                .map { NSValue(range: $0) }
            view.setAccessibilitySelectedTextRanges(ranges)
            try #require(view.accessibilitySelectedTextRanges() == ranges)
            try #require(view.selectedPlainText == "run A\nexit 0")
            try await split.checkPassageWarning(action)
            try #require(split.window.firstResponder === view)
            try #require(view.accessibilitySelectedTextRanges() == ranges)
            try split.checkUndisclosed()
            view.copy(nil)
            #expect(split.fixture.board.string(forType: .string) == "run A\nexit 0")
        }
    }

    @Test
    func sharingStillDetectsMultiplePassagesOutsideTheViewport() async throws {
        try await withEvidenceSplit { split in
            try await split.displayEvidence("run A\r\nexit 1\r\nrun B\r\nexit 0", until: "exit 0")
            let view = split.source
            view.selectedRanges = prismRanges(0..<5, 19..<25)
            try #require(view.selectedPlainText == "run A\nexit 0")
            split.human.resize(columns: 40, rows: 1)
            try #require(view.selectedRanges.count == 1 && view.historySelections.count == 2)
            try await split.checkPassageWarning("Share Selection…")
        }
    }

    @Test
    func onePassageKeepsItsTwoAdjacentLines() async throws {
        try await withEvidenceSplit { split in
            let text = "run A\nexit 0"
            try await split.displayEvidence("run A\r\nexit 0\r\nPRIVATE_482", until: "PRIVATE_482")
            let view = split.source
            view.setAccessibilitySelectedTextRanges([
                NSValue(range: NSRange(location: 0, length: 12))
            ])
            try #require(view.selectedPlainText == text)
            try split.app.pressSelectionButton("Ask", in: split.window)
            let draft = try #require(split.app.delegate.readers.drafts.last?.sharing)
            #expect(draft.excerpt.text == text)
            #expect(!draft.prompt.contains("PRIVATE_"))
            let citation = draft.excerpt.id + ":1-2"
            #expect(draft.excerpt.resolve(citation)?.range == NSRange(location: 0, length: 12))
            try split.checkUndisclosed()
        }
    }
}

extension SharingSplit {
    fileprivate func checkPassageWarning(_ action: String) async throws {
        let sends = human.process.sendCount
        switch action {
        case "Ask":
            try app.pressSelectionButton("Ask", in: window)
        case "shortcut":
            try app.press(.ask, in: window)
        case "context":
            try selectionContextMenu(source).choose("Share Selection…")
        default: try fixture.perform(action)
        }
        try #require(app.delegate.readers.drafts.isEmpty)
        try #require(human.process.sendCount == sends)
        try checkUndisclosed()
        try await eventually(window.attachedSheet?.isVisible, equals: true)
        let message = try #require(window.attachedSheet?.contentView)
        #expect(
            textValues(in: message).contains {
                $0.contains("continuous passage") && $0.contains("Copy")
            })
        try await dismissReadingWarning(window, message: "Select One Passage")
    }
}
