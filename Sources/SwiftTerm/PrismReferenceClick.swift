// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension PrismLinks {
    func referenceClick(_ word: Word, in session: PrismSession) -> SharedReferenceClick? {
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
