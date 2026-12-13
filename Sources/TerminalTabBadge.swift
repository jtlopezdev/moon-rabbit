// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

final class TerminalTabBadge: NSImageView {
    private(set) var content: TerminalTabBadgeContent

    init(_ content: TerminalTabBadgeContent, theme: TerminalTheme) {
        self.content = content
        super.init(frame: .zero)
        applyContent(theme)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        let dimension = CGFloat(TerminalBadgePixels.dimension)
        widthAnchor.constraint(equalToConstant: dimension).isActive = true
        heightAnchor.constraint(equalToConstant: dimension).isActive = true
    }

    required init?(coder: NSCoder) { nil }

    func update(_ content: TerminalTabBadgeContent, theme: TerminalTheme) {
        self.content = content
        applyContent(theme)
    }

    func applyTheme(_ theme: TerminalTheme) {
        if case .needsInput = content {
            contentTintColor = theme.attentionColor
        } else {
            contentTintColor = theme.accentColor
        }
    }

    private func applyContent(_ theme: TerminalTheme) {
        image =
            switch content {
            case .needsInput: Self.pixelImage(.needsInput)
            case .resultReady: Self.pixelImage(.resultReady)
            case .bell: NSImage(systemSymbolName: "bell.fill", accessibilityDescription: nil)
            }
        applyTheme(theme)
        let label = content.label
        toolTip = label
        setAccessibilityLabel(label)
        image?.accessibilityDescription = label
    }

    private static func pixelImage(_ pixels: TerminalBadgePixels) -> NSImage {
        let dimension = CGFloat(TerminalBadgePixels.dimension)
        let image = NSImage(size: NSSize(width: dimension, height: dimension), flipped: true) { _ in
            NSColor.black.setFill()
            for (y, row) in pixels.rows.enumerated() {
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
