import SwiftTerm

@testable import MoonRabbit

extension TerminalThemeTests {
    @Test(arguments: TerminalTheme.allCases)
    func appearanceResolvesEveryInk(_ theme: TerminalTheme) throws {
        let day = try #require(NSAppearance(named: .aqua))
        let night = try #require(NSAppearance(named: .darkAqua))
        for (color, ink) in [
            (theme.foregroundColor, theme.palette.foreground),
            (theme.backgroundColor, theme.palette.background),
            (theme.actionColor, theme.palette.action),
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

extension TerminalWindowTests {
    @Test(arguments: [10, 11])
    func programColorSurvivesThemeAndAppearanceChangesUntilReset(_ command: Int) async throws {
        let light = try #require(NSAppearance(named: .aqua))
        let dark = try #require(NSAppearance(named: .darkAqua))
        let controller = TerminalWindowController()
        let window = try #require(controller.window).scoped()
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
        try await eventually(appearanceMatches(dark, in: controller, theme: .venusRibbon))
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
        let window = try #require(controller.window).scoped()
        let terminal = controller.terminal
        var expected = try #require(terminal.terminalContentSnapshot(region: .rows(0..<0))).palette
        try #require(expected.count == 256)
        expected[1] = Color(red8: 0x12, green8: 0x34, blue8: 0x56)
        controller.open(indexedColorFixture)
        try await waitFor("the indexed and truecolor sample") { window.title == "palette-ready" }
        controller.applyTheme(.jupiterClover)
        try await terminal.sendLine("reset", until: window.title == "palette-reset")
        let content = try #require(terminal.terminalContentSnapshot(region: .rows(0..<1)))
        #expect(content.palette == expected)
        let row = try #require(content.rows.first)
        #expect(row.text == "IT")
        #expect(row.cells[0].attribute.fg == .ansi256(code: 1))
        #expect(row.cells[1].attribute.fg == .trueColor(red: 1, green: 2, blue: 3))
    }

    @Test
    func existingAndNewTabsShareTheXtermPaletteAfterAnAppearanceChange() async throws {
        let dark = try #require(NSAppearance(named: .darkAqua))
        let previous = NSApplication.shared.appearance
        defer { NSApplication.shared.appearance = previous }
        NSApplication.shared.appearance = NSAppearance(named: .aqua)
        let app = AppFixture(.waitingForInput)
        defer { app.close() }
        let (first, window) = try app.firstWindow()
        let initial = try #require(first.terminal.terminalContentSnapshot(region: .rows(0..<0)))
            .palette
        try #require(initial.count == 256)
        #expect(initial[196] == Color(red8: 255, green8: 0, blue8: 0))
        NSApplication.shared.appearance = dark
        try await eventually(appearanceMatches(dark, in: first))
        let second = try app.open(.newTab, in: window)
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

private let indexedColorFixture = shellFixture(
    #"""
    printf '\033]4;1;#123456\007\033[31mI\033[38;2;1;2;3mT\033[0m\n'
    printf '\033]0;palette-ready\007'
    IFS= read -r line || exit
    printf '\033]10;#2468AC\007\033]11;#123456\007\033]110\007\033]111\007'
    printf '\033]0;palette-reset\007'
    IFS= read -r line
    """#)
