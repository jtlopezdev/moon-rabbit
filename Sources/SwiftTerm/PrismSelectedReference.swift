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
        let before = old.attributedSubstring(from: range).string
        let after = next.attributedSubstring(from: range).string
        return before.utf8.elementsEqual(after.utf8)
    }
}

extension PrismTerminalView {
    func referenceText(_ selection: String, at range: NSRange) -> String {
        guard selection.contains("\n"), !referenceWraps.isEmpty else { return selection }
        let token = NSMutableString(string: selection)
        for index in (range.location..<NSMaxRange(range)).reversed()
        where referenceWraps.contains(index) {
            token.deleteCharacters(in: NSRange(location: index - range.location, length: 1))
        }
        return token as String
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
                let shown = terminal.displayedRevision, shown >= watch.firstRevision,
                terminal.selectedRange() == watch.range
            else { return false }
            // A press can beat the queued draw. Present one normal frame
            // synchronously only for an already established selection. Never
            // spin on a busy job or schedule a later focus change.
            if activating && shown != liveRevision { render() }
            return !isClosed && terminal.selectedReferenceWatch === watch
                && terminal.displayedRevision == liveRevision
        }
    }
}
