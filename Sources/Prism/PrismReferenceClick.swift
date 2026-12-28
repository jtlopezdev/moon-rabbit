// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension PrismLinks {
    func follow(at index: Int) -> Bool {
        guard let session, let window = session.terminal.window else { return false }
        guard let controller = window.windowController as? TerminalWindowController,
            let reveal = controller.onRevealCitation
        else { return false }
        let view = session.terminal
        guard
            let word = Self.visibleWord(
                in: view.string, at: index, joins: view.joins, clips: session.machine.viewportClips)
        else { return false }
        guard let click = referenceClick(word, in: session)
        else { return false }
        let shown = current(word, click: click, at: index, in: session)
        return reveal(view, shown ? click : .incomplete(id: click.id), word.range)
    }

    // A ⌘-click has no selection to watch. Recheck the full word under
    // the pointer, including its boundaries, if the PTY has advanced.
    private func current(
        _ word: Word, click: SharedReferenceClick, at index: Int, in session: PrismSession
    ) -> Bool {
        let view = session.terminal
        guard let shown = view.displayedRevision, !session.isClosed else { return false }
        if shown == session.liveRevision { return true }
        let joins = view.joins
        session.render()
        guard view.joins == joins,
            let next = Self.visibleWord(
                in: view.string, at: index, joins: joins, clips: session.machine.viewportClips),
            next.range == word.range, next.text.utf8.elementsEqual(word.text.utf8),
            referenceClick(next, in: session) == click
        else { return false }
        return !session.isClosed && view.displayedRevision == session.liveRevision
    }

    private func referenceClick(_ word: Word, in session: PrismSession) -> SharedReferenceClick? {
        guard word.text.utf8.count <= 128 else { return nil }
        let adjacent = SharedReferenceClick.neighbor(for: word.text).flatMap {
            neighbor($0, of: word, in: session)
        }
        return SharedReferenceClick.target(word.text, beside: adjacent)
    }

    private func neighbor(
        _ side: SharedReferenceClick.Neighbor, of word: Word, in session: PrismSession
    ) -> String? {
        let view = session.terminal
        let display = view.string as NSString
        let gap = side == .previousRow ? "\n  " : " "
        let length = gap.utf16.count
        let start = side == .next ? NSMaxRange(word.range) : word.range.location - length
        let index = side == .next ? start + length : start - 1
        guard start >= 0, start <= display.length - length,
            display.substring(with: NSRange(location: start, length: length)) == gap,
            let other = Self.visibleWord(
                in: view.string, at: index, joins: view.joins, clips: session.machine.viewportClips),
            other.text.utf8.count <= 128
        else { return nil }
        return other.text
    }
}
