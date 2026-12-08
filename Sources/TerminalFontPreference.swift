// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
struct TerminalFontPreference {
    private static let key = "terminalFontFamily"
    let defaults: UserDefaults

    var selected: (choice: TerminalFontChoice, font: NSFont) {
        let choice = TerminalFontChoice(family: defaults.string(forKey: Self.key))
        if let font = font(for: choice) { return (choice, font) }
        return (.system, Self.systemFont)
    }

    func select(_ choice: TerminalFontChoice) -> NSFont? {
        guard let font = font(for: choice) else { return nil }
        defaults.set(choice.family, forKey: Self.key)
        return font
    }

    static var systemFont: NSFont {
        .monospacedSystemFont(ofSize: CGFloat(TerminalTextZoom.defaultSize), weight: .regular)
    }

    func font(for choice: TerminalFontChoice) -> NSFont? {
        guard let family = choice.family else { return Self.systemFont }
        let size = CGFloat(TerminalTextZoom.defaultSize)
        let font = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size)
        guard let font, font.familyName == family, font.isFixedPitch else { return nil }
        return font
    }
}
