// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

final class TerminalTabBadge: NSImageView {
    let indicator: TerminalTabIndicator

    init(_ indicator: TerminalTabIndicator, theme: TerminalTheme) {
        self.indicator = indicator
        super.init(frame: .zero)
        applyTheme(theme)
        toolTip = indicator.label
        setAccessibilityElement(true)
        setAccessibilityLabel(indicator.label)
        widthAnchor.constraint(equalToConstant: 14).isActive = true
        heightAnchor.constraint(equalToConstant: 14).isActive = true
    }

    required init?(coder: NSCoder) { nil }

    func applyTheme(_ theme: TerminalTheme) {
        switch indicator {
        case .needsInput:
            image = Self.pixelImage(theme.needsInputPixels.rows)
            contentTintColor = theme.attentionColor
        case .resultReady:
            image = Self.pixelImage(theme.resultReadyPixels.rows)
            contentTintColor = theme.accentColor
        }
    }

    private static func pixelImage(_ rows: [Substring]) -> NSImage {
        let image = NSImage(size: NSSize(width: 14, height: 14), flipped: true) { _ in
            NSColor.black.setFill()
            for (y, row) in rows.enumerated() {
                for (x, pixel) in row.utf8.enumerated() where pixel == UInt8(ascii: "#") {
                    NSRect(x: x, y: y, width: 1, height: 1).fill()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
