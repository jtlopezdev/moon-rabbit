import Foundation

@MainActor
struct TerminalThemePreference {
    private static let key = "terminalTheme"
    private let defaults: UserDefaults
    private(set) var selected: TerminalTheme

    init(defaults: UserDefaults) {
        self.defaults = defaults
        selected = TerminalTheme.saved(defaults.string(forKey: Self.key))
    }

    mutating func select(_ theme: TerminalTheme) {
        selected = theme
        defaults.set(theme.rawValue, forKey: Self.key)
    }
}
