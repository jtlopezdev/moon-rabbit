// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Foundation

@MainActor
struct TerminalThemePreference {
    private static let key = "terminalTheme"
    private let defaults: UserDefaults

    var selected: TerminalTheme { TerminalTheme.saved(defaults.string(forKey: Self.key)) }

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    static func migrateLegacySelection(in defaults: UserDefaults, from domain: String) {
        let hasSelection = defaults.object(forKey: key) != nil
        let legacyValue = defaults.persistentDomain(forName: domain)?[key] as? String
        let theme = TerminalTheme.legacySelection(hasSelection: hasSelection, rawValue: legacyValue)
        if let theme {
            defaults.set(theme.rawValue, forKey: key)
        }
    }

    func select(_ theme: TerminalTheme) {
        guard theme != selected else { return }
        defaults.set(theme.rawValue, forKey: Self.key)
    }
}

extension TerminalTheme {
    var foregroundColor: NSColor { color(palette.foreground) }
    var backgroundColor: NSColor { color(palette.background) }
    var actionColor: NSColor { color(palette.action) }
    var attentionColor: NSColor { color(palette.attention) }
    var accentColor: NSColor { color(palette.accent) }

    func indicatorColors(against backing: NSColor, appearance: NSAppearance)
        -> (fill: NSColor, text: NSColor)
    {
        guard let rgb = backing.usingColorSpace(.sRGB) else {
            return (accentColor, backgroundColor)
        }
        let contrast = TerminalContrast(
            red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent)
        let colors = palette.indicatorColors(dark: appearance.usesDarkPalette, against: contrast)
        return (Self.color(rgb: colors.fill), Self.color(rgb: colors.text))
    }

    func color(_ ink: TerminalThemePalette.Ink) -> NSColor {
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
