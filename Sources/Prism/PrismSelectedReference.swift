// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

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
