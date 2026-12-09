import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [10, 11])
    func programColorSurvivesThemeAndAppearanceChangesUntilReset(_ command: Int) async throws {
        let light = try #require(NSAppearance(named: .aqua))
        let dark = try #require(NSAppearance(named: .darkAqua))
        let controller = TerminalWindowController()
        let window = try #require(controller.window)
        defer { window.close() }
        controller.open(paletteFixture(command))
        let custom = NSColor(srgbRed: 36 / 255, green: 104 / 255, blue: 172 / 255, alpha: 1)
        let foreground = command == 10
        let transitions: [(TerminalTheme, NSAppearance)] = [
            (.moonRabbit, light), (.marsAfterglow, light), (.marsAfterglow, dark),
            (.venusRibbon, dark),
        ]
        for (theme, appearance) in transitions {
            window.appearance = appearance
            controller.applyTheme(theme)
            try await waitFor("the shell override in \(theme) and \(appearance.name)") {
                appearanceMatches(
                    appearance, in: controller, theme: theme, foreground: foreground ? custom : nil,
                    background: foreground ? nil : custom)
            }
        }
        controller.terminal.send(txt: "reset\n")
        try await waitFor("the override to reset to Venus Ribbon in dark appearance") {
            appearanceMatches(dark, in: controller, theme: .venusRibbon)
        }
    }

    private func paletteFixture(_ command: Int) -> ShellLaunchPlan {
        let script = #"""
            printf '\033]%s;#2468AC\007' "$1"
            IFS= read -r line || exit
            printf '\033]%s\007' "$2"
            IFS= read -r line
            """#
        return ShellLaunchPlan(
            executable: "/bin/sh",
            arguments: ["-c", script, "sh", "\(command)", "\(command + 100)"],
            argumentZero: "sh", directory: "/private/tmp")
    }

    @Test
    func themeChangesAndDynamicColorResetsPreserveIndexedAndTruecolorOutput() async throws {
        let controller = TerminalWindowController()
        let window = try #require(controller.window)
        defer { window.close() }
        let terminal = controller.terminal
        var expected = try #require(terminal.terminalContentSnapshot(region: .rows(0..<0))).palette
        try #require(expected.count == 256)
        expected[1] = Color(red8: 0x12, green8: 0x34, blue8: 0x56)
        controller.open(indexedColorFixture)
        try await waitFor("the indexed and truecolor sample") { window.title == "palette-ready" }
        controller.applyTheme(.jupiterClover)
        terminal.send(txt: "reset\n")
        try await waitFor("the shell to reset its dynamic colors") {
            window.title == "palette-reset"
        }
        let content = try #require(terminal.terminalContentSnapshot(region: .rows(0..<1)))
        #expect(content.palette == expected)
        let row = try #require(content.rows.first)
        #expect(row.text == "IT")
        #expect(row.cells[0].attribute.fg == .ansi256(code: 1))
        #expect(row.cells[1].attribute.fg == .trueColor(red: 1, green: 2, blue: 3))
    }

    private var indexedColorFixture: ShellLaunchPlan {
        shellFixture(
            #"""
            printf '\033]4;1;#123456\007\033[31mI\033[38;2;1;2;3mT\033[0m\n'
            printf '\033]0;palette-ready\007'
            IFS= read -r line || exit
            printf '\033]10;#2468AC\007\033]11;#123456\007\033]110\007\033]111\007'
            printf '\033]0;palette-reset\007'
            IFS= read -r line
            """#)
    }

    @Test
    func existingAndNewTabsShareTheXtermPaletteAfterAnAppearanceChange() async throws {
        let dark = try #require(NSAppearance(named: .darkAqua))
        let previous = NSApplication.shared.appearance
        defer { NSApplication.shared.appearance = previous }
        NSApplication.shared.appearance = NSAppearance(named: .aqua)
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let window = try #require(first.window)
        let initial = try #require(first.terminal.terminalContentSnapshot(region: .rows(0..<0)))
            .palette
        try #require(initial.count == 256)
        #expect(initial[196] == Color(red8: 255, green8: 0, blue8: 0))
        NSApplication.shared.appearance = dark
        try await waitFor("the existing tab to adopt dark appearance") {
            appearanceMatches(dark, in: first)
        }
        try app.press("t", keyCode: 17, in: window)
        let second = try #require(app.delegate.controllers.last)
        try #require(first !== second)
        #expect(first.terminal.minimumContrastRatio >= CGFloat(TerminalContrast.textMinimum))
        #expect(second.terminal.minimumContrastRatio == first.terminal.minimumContrastRatio)
        #expect(first.terminal.terminalContentSnapshot(region: .rows(0..<0))?.palette == initial)
        #expect(second.terminal.terminalContentSnapshot(region: .rows(0..<0))?.palette == initial)
    }

    func appearanceMatches(
        _ appearance: NSAppearance, in controller: TerminalWindowController,
        theme: TerminalTheme = .moonRabbit, foreground: NSColor? = nil, background: NSColor? = nil
    ) -> Bool {
        guard let window = controller.window,
            let layerColor = controller.terminal.layer?.backgroundColor,
            let backing = NSColor(cgColor: layerColor)
        else { return false }
        var matches = false
        appearance.performAsCurrentDrawingAppearance {
            let foreground = foreground ?? theme.foregroundColor
            let background = background ?? theme.backgroundColor
            matches =
                matchesColor(controller.terminal.nativeForegroundColor, foreground)
                && matchesColor(controller.terminal.nativeBackgroundColor, background)
                && matchesColor(window.backgroundColor, background)
                && matchesColor(backing, background)
        }
        return matches
    }

    private func matchesColor(_ actual: NSColor, _ expected: NSColor) -> Bool {
        guard let actual = actual.usingColorSpace(.sRGB)?.cgColor.components,
            let expected = expected.usingColorSpace(.sRGB)?.cgColor.components
        else { return false }
        return zip(actual, expected).allSatisfy { abs($0 - $1) < 0.001 }
    }
}
