import Testing

@testable import MoonRabbit

struct TerminalThemeTests {
    @Test
    func moonRabbitUsesRoseForInputAndGoldForResultsOnBothBackgrounds() {
        let palette = TerminalTheme.moonRabbit.palette
        #expect(palette.background == (light: 0xf9edf6, dark: 0x201d3b))
        #expect(palette.foreground == (light: 0x412d55, dark: 0xf7e8fa))
        #expect(palette.attention == (light: 0xa83268, dark: 0xff99bc))
        #expect(palette.accent == (light: 0x895611, dark: 0xffd47d))
    }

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
