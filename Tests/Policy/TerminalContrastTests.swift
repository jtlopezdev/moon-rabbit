import Foundation
import Testing

@testable import MoonRabbit

struct TerminalContrastTests {
    @Test
    func contrastUsesWCAGRelativeLuminanceAndUnroundedRatios() {
        let white = TerminalContrast(0xffffff)
        let black = TerminalContrast(0x000000)
        #expect(black.ratio(against: black) == 1)
        #expect(abs(white.ratio(against: black) - 21) < 0.000_001)
        #expect(white.ratio(against: black) == black.ratio(against: white))
        #expect(TerminalContrast(0x767676).ratio(against: white) >= TerminalContrast.textMinimum)
        #expect(TerminalContrast(0x777777).ratio(against: white) < TerminalContrast.textMinimum)
    }

    @Test
    func contrastWeightsTheSRGBPrimariesIndependently() {
        let white = TerminalContrast(0xffffff)
        let primaries: [(UInt32, Double)] = [
            (0xff0000, 3.998), (0x00ff00, 1.372), (0x0000ff, 8.592),
        ]
        for (rgb, expected) in primaries {
            #expect(abs(TerminalContrast(rgb).ratio(against: white) - expected) < 0.001)
        }
    }

    @Test(arguments: TerminalTheme.allCases, [false, true])
    func focusEdgeUsesTheAccentUntilItLosesContrast(_ theme: TerminalTheme, dark: Bool) {
        let palette = theme.palette
        let accent = dark ? palette.accent.dark : palette.accent.light
        let defaultColor = dark ? palette.background.dark : palette.background.light
        #expect(palette.focusEdge(dark: dark, against: TerminalContrast(defaultColor)) == accent)
        let collision = TerminalContrast(accent)
        let edge = palette.focusEdge(dark: dark, against: collision)
        #expect(TerminalContrast(edge).ratio(against: collision) >= TerminalContrast.nonTextMinimum)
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
        let gray = 0x7313 / 65535.0
        let losesContrast = TerminalContrast(red: gray, green: gray, blue: gray)
        let gainsContrast = TerminalContrast(
            red: 0x5ace / 65535.0, green: 0x79ed / 65535.0, blue: 0x70e4 / 65535.0)
        let accent = TerminalContrast(palette.accent.dark)
        #expect(accent.ratio(against: losesContrast) > 3)
        #expect(accent.ratio(against: gainsContrast) < 3)
        #expect(palette.focusEdge(dark: true, against: losesContrast) == palette.background.light)
        #expect(palette.focusEdge(dark: true, against: gainsContrast) == palette.background.light)
    }

    @Test
    func focusEdgeChecksUnroundedRatiosAndChoosesTheStrongerThemeInk() {
        let palette = TerminalTheme.moonRabbit.palette
        #expect(palette.focusEdge(dark: true, against: TerminalContrast(0x727272)) == 0xebc987)
        #expect(palette.focusEdge(dark: true, against: TerminalContrast(0x737373)) == 0xf6f0fa)
        #expect(palette.focusEdge(dark: false, against: TerminalContrast(0x252525)) == 0x92652a)
        #expect(palette.focusEdge(dark: false, against: TerminalContrast(0x262626)) == 0xf6f0fa)
        #expect(palette.focusEdge(dark: false, against: TerminalContrast(0x808080)) == 0x23263f)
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
