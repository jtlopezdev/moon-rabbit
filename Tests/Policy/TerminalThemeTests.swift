import Testing

@testable import MoonRabbit

struct TerminalThemeTests {
    @Test(arguments: [nil, "retired", "pocketRadio", "pigeonPost"] as [String?])
    func missingUnknownAndRetiredPreferencesUseMoonRabbit(_ rawValue: String?) {
        #expect(TerminalTheme.saved(rawValue) == .moonRabbit)
    }

    @Test
    func onlyAValidLegacyThemeFillsAnUnsetSelection() {
        let migrated = TerminalTheme.legacySelection(hasSelection: false, rawValue: "mercuryMist")
        #expect(migrated == .mercuryMist)
        #expect(TerminalTheme.legacySelection(hasSelection: true, rawValue: "mercuryMist") == nil)
        #expect(TerminalTheme.legacySelection(hasSelection: false, rawValue: "retired") == nil)
        #expect(TerminalTheme.legacySelection(hasSelection: false, rawValue: nil) == nil)
    }

    @Test
    func themeCatalogKeepsItsNamesAndPreferenceIdentifiers() {
        #expect(
            TerminalTheme.allCases.map(\.rawValue) == [
                "moonRabbit", "mercuryMist", "marsAfterglow", "jupiterClover", "venusRibbon",
            ])
        #expect(
            TerminalTheme.allCases.map(\.title) == [
                "Moon Rabbit", "Mercury Mist", "Mars Afterglow", "Jupiter Clover", "Venus Ribbon",
            ])
    }

    @Test(arguments: TerminalTheme.allCases)
    func namedChoicesRoundTrip(_ theme: TerminalTheme) {
        #expect(TerminalTheme.saved(theme.rawValue) == theme)
    }
}
