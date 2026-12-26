// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Copy can flatten several ranges into a single string. Retain just the
/// continuity decision and a weak route back to the originating tab.
@MainActor
struct TerminalKeptOrigin {
    weak var terminal: TerminalWindow?
    let continuous: Bool
}

extension TerminalApplicationDelegate {
    var keptQuestionSource: (source: TerminalReadingWindow, host: TerminalWindow)? {
        guard isRunning, pendingClosePrompt == nil, copyActivity != nil,
            let source = windowSelection().key as? TerminalReadingWindow,
            readers.windows.contains(source), source.canPresentSheet,
            source.reading.sharing == nil, source.firstResponder === source.reading.textView,
            source.reading.hasTextSelection, let host = source.origin?.terminal,
            controllers.contains(where: { $0.window === host }),
            host.canRevealTerminalTab, host.canDockKeptQuestion
        else { return nil }
        return (source, host)
    }

    func askFromKeptText() {
        guard let (source, host) = keptQuestionSource, let activity = copyActivity else { return }
        let view = source.reading.textView
        guard source.origin?.continuous == true else {
            return explainSeparatePassages(in: source, keptGaps: true)
        }
        guard view.selectedRanges.count == 1 else { return explainSeparatePassages(in: source) }
        let selection = view.selectedRange()
        let kept = view.string
        guard let range = selection.terminalTextRange(in: kept) else {
            return explainReadingFailure(
                .partialCharacter, scope: .selection, in: source, sharing: true)
        }
        let passage = String(kept[range])
        let reader = makeSharedReading(
            passage, activity: activity, sourceTitle: "Show in Kept Text"
        ) {
            [weak self, weak source] in
            self?.showKeptPassage(selection, text: passage, in: source) == true
        }
        readers.present(reader, beside: host)
        host.revealTerminalTab()
        reader.sharing?.question.selectText(nil)
    }

    private func showKeptPassage(
        _ range: NSRange, text: String, in source: TerminalReadingWindow?
    ) -> Bool {
        guard isRunning, pendingClosePrompt == nil, let source, readers.windows.contains(source),
            source.canRevealTerminalTab
        else { return false }
        let view = source.reading.textView
        let kept = view.string
        guard let selected = range.terminalTextRange(in: kept),
            kept[selected].utf8.elementsEqual(text.utf8)
        else { return false }
        focusPane(view, in: source)
        view.setSelectedRange(range)
        view.scrollRangeToVisible(range)
        return source.firstResponder === view && view.selectedRange() == range
    }
}
