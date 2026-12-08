// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

enum TerminalTabShortcut {
    static let lastDigit = 9
    static let digits = 1...lastDigit

    static func index(for digit: Int, tabCount: Int) -> Int? {
        guard tabCount > 1, digits.contains(digit) else { return nil }
        if digit == lastDigit { return tabCount - 1 }
        return digit <= tabCount ? digit - 1 : nil
    }
}
