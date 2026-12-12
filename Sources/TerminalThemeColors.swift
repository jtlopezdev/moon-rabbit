// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalTheme {
    var foregroundColor: NSColor { color(palette.foreground) }
    var backgroundColor: NSColor { color(palette.background) }
    var attentionColor: NSColor { color(palette.attention) }
    var accentColor: NSColor { color(palette.accent) }

    func focusEdgeColor(against backing: NSColor, appearance: NSAppearance) -> NSColor {
        guard let rgb = backing.usingColorSpace(.sRGB) else { return accentColor }
        let contrast = TerminalContrast(
            red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent)
        return Self.color(
            rgb: palette.focusEdge(dark: appearance.usesDarkPalette, against: contrast))
    }

    private func color(_ ink: TerminalThemePalette.Ink) -> NSColor {
        NSColor(name: nil) { appearance in
            Self.color(rgb: appearance.usesDarkPalette ? ink.dark : ink.light)
        }
    }

    private static func color(rgb: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}

extension NSAppearance {
    var usesDarkPalette: Bool { bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
}
