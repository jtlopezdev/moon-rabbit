// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    enum PassageSource: CaseIterable {
        static let line = "run 7 🐇"
        case keep, share, ask, askFromKeep
        var command: String {
            switch self {
            case .keep: "Keep Selection"
            case .share: "Share Selection…"
            case .ask, .askFromKeep: "Ask About Selection…"
            }
        }
    }

    @Test(arguments: PassageSource.allCases)
    func passagesRequireWholeCharacters(_ source: PassageSource) async throws {
        try await withEvidenceSplit { split in
            let line = PassageSource.line
            try await split.displayEvidence(line, until: line)
            let kept = source == .askFromKeep ? try split.keepOutput() : nil
            defer { kept?.close() }
            let view: NSTextView = kept?.reading.textView ?? split.source
            try await rejectPartialEmoji(source.command, in: view, split: split, kept: kept)
            if let kept {
                _ = try kept.choosePassage(line)
                let draft = try split.askFromKeep(kept)
                #expect(draft.excerpt.text.utf8.elementsEqual(line.utf8))
            }
        }
    }

    private func rejectPartialEmoji(
        _ command: String, in view: NSTextView, split: SharingSplit, kept: TerminalReadingWindow?
    ) async throws {
        let window: NSWindow = kept ?? split.window
        let range = NSRange(location: 0, length: PassageSource.line.utf16.count - 1)
        view.setAccessibilitySelectedTextRange(range)
        try #require(view.selectedRange() == range)
        let readers = split.app.delegate.readers
        try split.fixture.perform(command)
        try #require(readers.drafts.isEmpty)
        if kept == nil { try #require(readers.windows.isEmpty) }
        try split.checkUndisclosed()
        try await dismissReadingWarning(window, message: "whole characters")
        #expect(view.selectedRange() == range)
        #expect(window.firstResponder === view)
        try split.checkUndisclosed()
    }
}
