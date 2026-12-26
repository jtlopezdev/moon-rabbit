// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit

extension SharingSplit {
    func keyForCommands(_ window: NSWindow) {
        fixture.app.delegate.windowSelection = { [weak window] in
            TerminalWindowSelection(key: window, main: window, ordered: [window].compactMap { $0 })
        }
    }

    func keepOutput(_ title: String = "Keep Visible Text") throws -> TerminalReadingWindow {
        let readers = fixture.app.delegate.readers
        let count = readers.windows.count
        try fixture.perform(title)
        try #require(readers.windows.count == count + 1)
        let kept = try #require(readers.windows.last)
        keyForCommands(kept)
        try #require(kept.firstResponder === kept.reading.textView)
        return kept
    }

    func askFromKeep(_ kept: TerminalReadingWindow, shortcut: Bool = false)
        throws -> TerminalSelectionSharing
    {
        let readers = fixture.app.delegate.readers
        let count = readers.drafts.count
        let windows = readers.windows
        if shortcut {
            try fixture.app.press(
                "A", keyCode: UInt16(kVK_ANSI_A), in: kept, modifiers: [.shift, .command])
        } else {
            try fixture.perform("Ask About Selection…")
        }
        try #require(readers.windows == windows && readers.drafts.count == count + 1)
        keyForCommands(window)
        let reader = try #require(readers.drafts.last)
        let draft = try #require(reader.sharing)
        try #require(reader.hostWindow === window)
        try #require(draft.question.currentEditor() === window.firstResponder)
        try #require(draft.lastQueued == nil && draft.question.stringValue.isEmpty)
        return draft
    }

    func keptAction(_ title: String, draft: TerminalSelectionSharing) throws -> NSMenuItem {
        let count = draft.excerpt.lineCount
        let menu = try menu(for: count == 1 ? "1 line" : "\(count) lines")
        let item = try #require(menu.item(withTitle: title))
        try #require(item.isEnabled)
        return item
    }
}

extension TerminalReadingWindow {
    func choosePassage(_ literal: String) throws -> NSRange {
        let range = (reading.textView.string as NSString).range(of: literal, options: .literal)
        try #require(range.location != NSNotFound)
        reading.searchField.stringValue = literal
        reading.nextButton.performClick(nil)
        try #require(firstResponder === reading.textView)
        try #require(reading.textView.selectedRange() == range)
        return range
    }
}
