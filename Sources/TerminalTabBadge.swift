// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

final class TerminalTabBadge: NSImageView {
    let content: TerminalTabBadgeContent

    init(_ content: TerminalTabBadgeContent, theme: TerminalTheme) {
        self.content = content
        super.init(frame: .zero)
        applyTheme(theme)
        toolTip = content.label
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(content.label)
        widthAnchor.constraint(equalToConstant: 14).isActive = true
        heightAnchor.constraint(equalToConstant: 14).isActive = true
    }

    required init?(coder: NSCoder) { nil }

    func applyTheme(_ theme: TerminalTheme) {
        switch content {
        case .program(.needsInput):
            image = Self.pixelImage(theme.needsInputPixels.rows)
            contentTintColor = theme.attentionColor
        case .program(.resultReady):
            image = Self.pixelImage(theme.resultReadyPixels.rows)
            contentTintColor = theme.accentColor
        case .bell:
            image = NSImage(systemSymbolName: "bell.fill", accessibilityDescription: nil)
            contentTintColor = theme.accentColor
        }
        image?.accessibilityDescription = content.label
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
