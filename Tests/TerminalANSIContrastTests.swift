import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func reportTerminalANSIContrastAgainstThemeBackgrounds() async throws {
        let controller = TerminalWindowController()
        let window = try #require(controller.window)
        defer { window.close() }
        let light = try #require(NSAppearance(named: .aqua))
        let dark = try #require(NSAppearance(named: .darkAqua))
        let rows =
            try await ansiContrastRows(for: light, in: controller)
            + ansiContrastRows(for: dark, in: controller)
        let minimum = TerminalContrast.textMinimum
        let report =
            ([
                "## Terminal ANSI contrast",
                "",
                "Palette colors below \(minimum):1 against each default background, before renderer adjustments.",
                "",
                "| Theme | Appearance | Standard colors | Extended colors | Standard color indexes below minimum |",
                "| --- | --- | ---: | ---: | --- |",
            ] + rows).joined(separator: "\n") + "\n"
        if let path = ProcessInfo.processInfo.environment["MOON_RABBIT_ANSI_CONTRAST_REPORT"] {
            try report.write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
        } else {
            print(report)
        }
    }

    private func ansiContrastRows(
        for appearance: NSAppearance, in controller: TerminalWindowController
    ) async throws -> [String] {
        let window = try #require(controller.window)
        window.appearance = appearance
        let dark = appearance.name == .darkAqua
        var rows: [String] = []
        for theme in TerminalTheme.allCases {
            controller.applyTheme(theme)
            try await waitFor("\(theme.title) terminal colors to apply") {
                appearanceMatches(appearance, in: controller, theme: theme)
            }
            let palette = try #require(
                controller.terminal.terminalContentSnapshot(region: .rows(0..<0))?.palette)
            try #require(palette.count == 256)
            let background = TerminalContrast(
                dark ? theme.palette.background.dark : theme.palette.background.light)
            rows.append(ansiContrastRow(for: palette, on: background, theme: theme, dark: dark))
        }
        return rows
    }

    private func ansiContrastRow(
        for palette: [SwiftTerm.Color], on background: TerminalContrast, theme: TerminalTheme,
        dark: Bool
    ) -> String {
        let appearance = dark ? "Dark" : "Light"
        let ratios = palette.map { color in
            TerminalContrast(
                red: Double(color.red) / 65_535, green: Double(color.green) / 65_535,
                blue: Double(color.blue) / 65_535
            ).ratio(against: background)
        }
        let standardRatios = ratios.prefix(16)
        let standard = standardRatios.indices.filter {
            standardRatios[$0] < TerminalContrast.textMinimum
        }
        let extended = ratios.dropFirst(16).count { $0 < TerminalContrast.textMinimum }
        let indexes = standard.map(String.init).joined(separator: ", ")
        let counts = "\(standard.count)/16 | \(extended)/240"
        return "| \(theme.title) | \(appearance) | \(counts) | \(indexes) |"
    }
}
