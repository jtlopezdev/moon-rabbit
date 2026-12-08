import AppKit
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

    @Test(arguments: TerminalTheme.allCases)
    func appearanceResolvesEveryInk(_ theme: TerminalTheme) throws {
        let day = try #require(NSAppearance(named: .aqua))
        let night = try #require(NSAppearance(named: .darkAqua))
        for (color, ink) in [
            (theme.foregroundColor, theme.palette.foreground),
            (theme.backgroundColor, theme.palette.background),
            (theme.attentionColor, theme.palette.attention),
            (theme.accentColor, theme.palette.accent),
        ] {
            try expectColor(color, in: day, rgb: ink.light)
            try expectColor(color, in: night, rgb: ink.dark)
            #expect(ink.light != ink.dark)
        }
    }

    private func expectColor(_ color: NSColor, in appearance: NSAppearance, rgb: UInt32) throws {
        let actual = try resolved(color, in: appearance)
        #expect(abs(actual.redComponent - CGFloat((rgb >> 16) & 255) / 255) < 0.001)
        #expect(abs(actual.greenComponent - CGFloat((rgb >> 8) & 255) / 255) < 0.001)
        #expect(abs(actual.blueComponent - CGFloat(rgb & 255) / 255) < 0.001)
        #expect(actual.alphaComponent == 1)
    }

    @Test(arguments: TerminalTheme.allCases, [NSAppearance.Name.aqua, .darkAqua])
    func textAndIndicatorsContrastWithTheBackground(
        _ theme: TerminalTheme, _ appearanceName: NSAppearance.Name
    ) throws {
        let appearance = try #require(NSAppearance(named: appearanceName))
        let background = try luminance(of: resolved(theme.backgroundColor, in: appearance))
        let text = try luminance(of: resolved(theme.foregroundColor, in: appearance))
        #expect(contrast(text, background) >= 7)
        for ink in [theme.accentColor, theme.attentionColor] {
            let indicator = try luminance(of: resolved(ink, in: appearance))
            #expect(contrast(indicator, background) >= 3)
        }
    }

    private func resolved(_ color: NSColor, in appearance: NSAppearance) throws -> NSColor {
        var result: NSColor?
        appearance.performAsCurrentDrawingAppearance { result = color.usingColorSpace(.sRGB) }
        return try #require(result)
    }

    private func luminance(of color: NSColor) -> CGFloat {
        func linear(_ value: CGFloat) -> CGFloat {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent)
            + 0.0722 * linear(color.blueComponent)
    }

    private func contrast(_ first: CGFloat, _ second: CGFloat) -> CGFloat {
        (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }
}
