// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Keep the system text and background colors together over translucent panels.
final class TerminalTextLabel: NSTextField {
    override var allowsVibrancy: Bool { false }

    static func wrapping(_ text: String) -> TerminalTextLabel {
        let label = TerminalTextLabel(labelWithString: text)
        label.textColor = .textColor
        label.backgroundColor = .textBackgroundColor
        label.drawsBackground = true
        label.maximumNumberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        return label
    }
}
