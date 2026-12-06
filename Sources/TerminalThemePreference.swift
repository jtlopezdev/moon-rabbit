// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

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
