import Foundation
import Testing

@testable import MoonRabbit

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
        #expect(
            palette.indicatorColors(dark: true, against: losesContrast).fill
                == palette.background.dark)
        #expect(
            palette.indicatorColors(dark: true, against: gainsContrast).fill
                == palette.background.dark)
    }

    @Test
    func focusEdgeChecksUnroundedRatiosAndChoosesTheStrongerThemeInk() {
        let palette = TerminalTheme.moonRabbit.palette
        let cases: [(dark: Bool, backing: UInt32, expected: UInt32)] = [
            (true, 0x7b7b7b, palette.accent.dark),
            (true, 0x7c7c7c, palette.background.dark),
            (false, 0x131313, palette.accent.light),
            (false, 0x141414, palette.background.light),
            (false, 0x808080, palette.background.dark),
        ]
        for (dark, backing, expected) in cases {
            #expect(
                palette.indicatorColors(dark: dark, against: TerminalContrast(backing)).fill
                    == expected)
        }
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
