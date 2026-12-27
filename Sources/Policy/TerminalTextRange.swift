// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

extension NSRange {
    /// AppKit selections count UTF-16 code units. Darwin can construct a
    /// Swift range halfway through a surrogate pair. Slicing there can lose
    /// the character or include a unit outside the selection.
    func terminalTextRange(in text: String) -> Range<String.Index>? {
        guard location >= 0, length >= 0, location <= text.utf16.count - length,
            let range = Range(self, in: text),
            range.lowerBound.samePosition(in: text.unicodeScalars) != nil,
            range.upperBound.samePosition(in: text.unicodeScalars) != nil
        else { return nil }
        return range
    }
}
