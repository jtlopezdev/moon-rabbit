import Foundation
import Testing

@testable import MoonRabbit

struct TerminalThemeTests {
    @Test
    func moonRabbitUsesRoseForInputAndReviewAndGoldForResultsAndInsertion() {
        let palette = TerminalTheme.moonRabbit.palette
        #expect(palette.background == (light: 0xf9edf6, dark: 0x201d3b))
        #expect(palette.foreground == (light: 0x412d55, dark: 0xf7e8fa))
        #expect(palette.action == (light: 0x6b419c, dark: 0xd5b9ff))
        #expect(palette.attention == (light: 0xa83268, dark: 0xff99bc))
        #expect(palette.accent == (light: 0x895611, dark: 0xffd47d))
        let colors = SharedSelectionPalette(palette)
        #expect(colors.panel == (light: 0xfdf8fc, dark: 0x2a2644))
        #expect(colors.rule == (light: 0xcec5d2, dark: 0x5d5772))
        #expect(colors.muted == (light: 0x5d4b6e, dark: 0xcec1d6))
        #expect(colors.review == (light: 0x902b59, dark: 0xff99bc))
        #expect(colors.insert == (light: 0x764a0f, dark: 0xffd47d))
        #expect(colors.highlight == (light: 0xe9d0de, dark: 0x41304e))
    }

    @Test(arguments: [nil, "retired", "pocketRadio", "pigeonPost"] as [String?])
    func missingUnknownAndRetiredPreferencesUseMoonRabbit(_ rawValue: String?) {
        #expect(TerminalTheme.saved(rawValue) == .moonRabbit)
    }

    @Test
    func onlyAValidLegacyThemeFillsAnUnsetSelection() {
        expectPolicy(
            TerminalTheme.legacySelection(hasSelection:rawValue:),
            ((false, "mercuryMist"), .mercuryMist), ((true, "mercuryMist"), nil),
            ((false, "retired"), nil), ((false, nil), nil))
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
        for theme in TerminalTheme.allCases {
            #expect(TerminalTheme.saved(theme.rawValue) == theme)
        }
    }
}

struct TerminalContrastTests {
    @Test(arguments: TerminalTheme.allCases, [false, true])
    func agentQuestionsKeepTheirTextLegible(_ theme: TerminalTheme, dark: Bool) {
        let colors = theme.palette
        let draft = SharedSelectionPalette(colors)
        let title = SharedSelectionPalette.buttonText
        func contrast(_ ink: TerminalThemePalette.Ink) -> TerminalContrast {
            TerminalContrast(dark ? ink.dark : ink.light)
        }
        for (text, surface) in [
            (colors.action, colors.background), (colors.action, draft.panel),
            (colors.foreground, draft.panel), (colors.foreground, draft.highlight),
            (draft.muted, draft.panel), (draft.review, colors.background),
            (title, draft.review), (title, draft.insert),
        ] {
            let ratio = contrast(text).ratio(against: contrast(surface))
            #expect(ratio >= TerminalContrast.textMinimum, "\(text) over \(surface)")
        }
    }

    @Test
    func contrastUsesWCAGRelativeLuminanceAndUnroundedRatios() {
        let white = TerminalContrast(0xffffff)
        let black = TerminalContrast(0x000000)
        #expect(black.ratio(against: black) == 1)
        #expect(abs(white.ratio(against: black) - 21) < 0.000_001)
        #expect(white.ratio(against: black) == black.ratio(against: white))
        // The sRGB breakpoint itself still uses linear scaling.
        let gray = TerminalContrast(red: 0.04045, green: 0.04045, blue: 0.04045)
        #expect(abs(gray.ratio(against: black) - 1.0626160990712) < 1e-10)
        #expect(TerminalContrast(0x767676).ratio(against: white) >= TerminalContrast.textMinimum)
        #expect(TerminalContrast(0x777777).ratio(against: white) < TerminalContrast.textMinimum)

        let primaries: [(UInt32, Double)] = [
            (0xff0000, 3.998), (0x00ff00, 1.372), (0x0000ff, 8.592),
        ]
        for (rgb, expected) in primaries {
            #expect(abs(TerminalContrast(rgb).ratio(against: white) - expected) < 0.001)
        }
    }

    @Test(arguments: TerminalTheme.allCases, [false, true])
    func selectionAndFocusUseTheAccentUntilItLosesContrast(_ theme: TerminalTheme, dark: Bool) {
        let palette = theme.palette
        let accent = dark ? palette.accent.dark : palette.accent.light
        let defaultColor = dark ? palette.background.dark : palette.background.light
        for color in [defaultColor, accent, 0x000000, 0xffffff, 0x808080] {
            let backing = TerminalContrast(color)
            let colors = palette.indicatorColors(dark: dark, against: backing)
            let fill = TerminalContrast(colors.fill)
            let text = TerminalContrast(colors.text)
            if color == defaultColor { #expect(colors.fill == accent) }
            #expect(fill.ratio(against: backing) >= TerminalContrast.nonTextMinimum)
            #expect(text.ratio(against: fill) >= TerminalContrast.textMinimum)
        }
    }

    @Test(arguments: TerminalTheme.allCases)
    func fallbackInksSpanEnoughContrastForAnyBacking(_ theme: TerminalTheme) {
        let pair = theme.palette.background
        let span = TerminalContrast(pair.light).ratio(against: TerminalContrast(pair.dark))
        // For an intermediate luminance the two contrast ratios multiply to the span.
        #expect(span >= TerminalContrast.nonTextMinimum * TerminalContrast.nonTextMinimum)
    }

    @Test
    func focusEdgeRequiresContrastBeforeAndAfterPixelRounding() {
        let palette = TerminalTheme.moonRabbit.palette
        let losesContrast = TerminalContrast(
            red: 0x8811 / 65535.0, green: 0x7801 / 65535.0, blue: 0x7801 / 65535.0)
        let gray = 0x7be8 / 65535.0
        let gainsContrast = TerminalContrast(red: gray, green: gray, blue: gray)
        let accent = TerminalContrast(palette.accent.dark)
        #expect(accent.ratio(against: losesContrast) > 3)
        #expect(accent.ratio(against: TerminalContrast(0x887878)) < 3)
        #expect(accent.ratio(against: gainsContrast) < 3)
        #expect(accent.ratio(against: TerminalContrast(0x7b7b7b)) > 3)
        for backing in [losesContrast, gainsContrast] {
            let colors = palette.indicatorColors(dark: true, against: backing)
            #expect(colors.fill == palette.background.dark, "\(backing)")
        }
    }

    @Test
    func focusEdgeChecksUnroundedRatiosAndChoosesTheStrongerThemeInk() {
        let palette = TerminalTheme.moonRabbit.palette
        func fill(_ dark: Bool, _ backing: UInt32) -> UInt32 {
            palette.indicatorColors(dark: dark, against: TerminalContrast(backing)).fill
        }
        expectPolicy(
            fill, ((true, 0x7b7b7b), palette.accent.dark),
            ((true, 0x7c7c7c), palette.background.dark), ((false, 0x131313), palette.accent.light),
            ((false, 0x141414), palette.background.light),
            ((false, 0x808080), palette.background.dark))
    }

    @Test(arguments: TerminalTheme.allCases, [false, true])
    func themeDefaultsMeetContrastMinimums(_ theme: TerminalTheme, dark: Bool) {
        let palette = theme.palette
        let background = TerminalContrast(dark ? palette.background.dark : palette.background.light)
        let appearance = dark ? "dark" : "light"
        let swatches: [(name: String, color: TerminalThemePalette.Ink, minimum: Double)] = [
            ("terminal text", palette.foreground, TerminalContrast.textMinimum),
            ("attention badge", palette.attention, TerminalContrast.nonTextMinimum),
            ("result badge and pane divider", palette.accent, TerminalContrast.nonTextMinimum),
        ]
        for swatch in swatches {
            let color = TerminalContrast(dark ? swatch.color.dark : swatch.color.light)
            let ratio = color.ratio(against: background)
            #expect(
                ratio >= swatch.minimum,
                "\(theme.title) in \(appearance), \(swatch.name) against the theme background")
        }
    }
}
