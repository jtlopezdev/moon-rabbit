import Foundation
import Testing

@testable import MoonRabbit

struct TerminalContrast {
    static let textMinimum = 4.5
    static let nonTextMinimum = 3.0

    private let luminance: Double

    init(_ rgb: UInt32) {
        self.init(
            red: Double((rgb >> 16) & 255) / 255,
            green: Double((rgb >> 8) & 255) / 255,
            blue: Double(rgb & 255) / 255)
    }

    init(red: Double, green: Double, blue: Double) {
        luminance =
            0.2126 * Self.linear(red) + 0.7152 * Self.linear(green)
            + 0.0722 * Self.linear(blue)
    }

    func ratio(against other: Self) -> Double {
        (max(luminance, other.luminance) + 0.05) / (min(luminance, other.luminance) + 0.05)
    }

    private static func linear(_ component: Double) -> Double {
        component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
    }
}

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
