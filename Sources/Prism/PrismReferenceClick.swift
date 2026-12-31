// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension PrismLinks {
    func follow(at index: Int) -> Bool {
        guard let session, let window = session.terminal.window else { return false }
        guard let controller = window.windowController as? TerminalWindowController,
            let application = controller.draftPairing?.application
        else { return false }
        let view = session.terminal
        guard
            let word = Self.visibleWord(
                in: view.string, at: index, joins: view.joins, clips: session.machine.viewportClips)
        else { return false }
        guard let click = referenceClick(word, in: session)
        else { return false }
        let shown = current(word, click: click, at: index, in: session)
        return application.follow(
            shown ? click : .incomplete(id: click.id), from: view, at: word.range)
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

/// Identity for one explicit, resolved reference. Only the offers retain it.
/// Replacing the selected bytes breaks continuity, even on a later redraw
/// which puts identical text back at exactly the same coordinates.
final class PrismSelectedReference {
    let range: NSRange
    let firstRevision: UInt64

    init(_ range: NSRange, revision: UInt64) {
        self.range = range
        firstRevision = revision
    }

    func unchanged(from old: NSTextStorage, to next: NSAttributedString) -> Bool {
        guard NSMaxRange(range) <= min(old.length, next.length) else { return false }
        let before = old.terminalSpan(range, removing: []).string
        let after = next.terminalSpan(range, removing: []).string
        return before.utf8.elementsEqual(after.utf8)
    }
}

extension PrismTerminalView {
    // Map the explicit selection using the offsets from paint. Do not read
    // adjacent terminal text to locate its physical rows.
    func referenceRows(for range: NSRange) -> Range<Int> {
        let first = rowBreaks.prefix { $0 < range.location }.count
        let last = rowBreaks.prefix { $0 < NSMaxRange(range) }.count
        return first..<(last + 1)
    }

    func keepsReference(in next: NSAttributedString) -> Bool {
        guard let watch = selectedReferenceWatch, let textStorage,
            selectedRanges.count == 1, selectedRange() == watch.range
        else { return false }
        return watch.unchanged(from: textStorage, to: next)
    }

    func watchSelectedReference(at revision: UInt64) -> PrismSelectedReference {
        let range = selectedRange()
        if let watch = selectedReferenceWatch, watch.range == range { return watch }
        let watch = PrismSelectedReference(range, revision: revision)
        selectedReferenceWatch = watch
        return watch
    }
}

extension PrismSession {
    func watchSelectedReference() -> @MainActor (Bool) -> Bool {
        let watch = terminal.watchSelectedReference(at: liveRevision)
        return { [weak self] activating in
            guard let self, !isClosed, terminal.selectedReferenceWatch === watch,
                let shown = terminal.displayedRevision, terminal.selectedRange() == watch.range
            else { return false }
            if activating && shown != liveRevision {
                guard checkPendingFrame(for: watch, shown: shown) else { return false }
            }
            return !isClosed && terminal.selectedReferenceWatch === watch
                && terminal.displayedRevision == liveRevision
        }
    }

    private func checkPendingFrame(for watch: PrismSelectedReference, shown: UInt64) -> Bool {
        // If the selection began behind intake, even an identical rewrite
        // of its rows is unverified. An unrelated spinner can still advance.
        let previous = shown < watch.firstRevision ? machine : nil
        let rows = terminal.referenceRows(for: watch.range)
        render()
        guard let previous else { return true }
        guard rows == terminal.referenceRows(for: watch.range) else { return false }
        return machine.sharesViewportRows(rows, with: previous)
    }
}
