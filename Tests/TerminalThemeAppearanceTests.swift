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
    @Test(arguments: [true, false])
    func programColorSurvivesThemeAndAppearanceChanges(foreground: Bool) async throws {
        let light = try #require(NSAppearance(named: .aqua))
        let dark = try #require(NSAppearance(named: .darkAqua))
        let (_, controller, window) = try HostedCommandWindow(.waitingForInput).openWindow()
        let terminal = controller.terminal
        // These two colors have enough contrast for the requested ink to stay unadjusted.
        let fixed = NSColor(srgbRed: 36 / 255, green: 104 / 255, blue: 172 / 255, alpha: 1)
        let code = foreground ? "38;2;36;104;172;107" : "97;48;2;36;104;172"
        terminal.feed(text: "\u{1b}[\(code)mM\u{1b}[0mD")
        let transitions: [(TerminalTheme, NSAppearance)] = [
            (.moonRabbit, light), (.marsAfterglow, light), (.marsAfterglow, dark),
            (.venusRibbon, dark),
        ]
        for (theme, appearance) in transitions {
            window.appearance = appearance
            controller.applyTheme(theme)
            try await eventually(appearanceMatches(appearance, in: controller, theme: theme))
            let key: NSAttributedString.Key = foreground ? .foregroundColor : .backgroundColor
            #expect(try terminal.cellColor(key, at: 0) == fixed)
            try terminal.expectDefaultColors(at: 1, theme: theme)
        }
    }

    @Test
    func themeChangesAndDynamicColorResetsPreserveIndexedAndTruecolorOutput() async throws {
        let (_, controller, _) = try HostedCommandWindow(indexedColorFixture).openWindow()
        let terminal = controller.terminal
        try await terminal.expectVisibleLine("IT")
        controller.applyTheme(.jupiterClover)
        try await terminal.sendLine("reset", until: terminal.visibleLines.contains("reset-done"))
        let row = try #require(terminal.session.machine.viewportContent.first)
        try #require(row.count >= 2)
        #expect(row[0].style.foreground == .indexed(1))
        #expect(row[1].style.foreground == .rgb(1, 2, 3))
        #expect(terminal.visibleLines.first == "IT")
        let paint = try PrismViewPaint(
            font: #require(terminal.font), theme: .jupiterClover,
            dark: terminal.effectiveAppearance.usesDarkPalette)
        for index in 0...1 {
            let expected = paint.colors(for: row[index].style)
            #expect(try terminal.cellColor(.foregroundColor, at: index) == expected.text)
            #expect(try terminal.cellColor(.backgroundColor, at: index) == expected.backing)
        }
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
        let sample = "\u{1b}[48;5;196mM\u{1b}[0m"
        first.terminal.feed(text: sample)
        let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        #expect(try first.terminal.cellColor(.backgroundColor, at: 0) == red)
        NSApplication.shared.appearance = dark
        try await eventually(appearanceMatches(dark, in: first))
        let second = try app.open(.newTab, in: window)
        try #require(first !== second)
        second.terminal.feed(text: sample)
        for terminal in [first.terminal, second.terminal] {
            let fill = try terminal.cellColor(.backgroundColor, at: 0)
            let ink = try terminal.cellColor(.foregroundColor, at: 0)
            #expect(fill == red)
            #expect(
                try contrastColor(ink).ratio(against: contrastColor(fill))
                    >= TerminalContrast.textMinimum)
        }
    }

    func appearanceMatches(
        _ appearance: NSAppearance, in controller: TerminalWindowController,
        theme: TerminalTheme = .moonRabbit
    ) -> Bool {
        guard let window = controller.window,
            controller.terminal.effectiveAppearance.usesDarkPalette == appearance.usesDarkPalette
        else { return false }
        var matches = false
        appearance.performAsCurrentDrawingAppearance {
            let expected = theme.backgroundColor.usingColorSpace(.sRGB)
            matches =
                controller.terminal.backgroundColor.usingColorSpace(.sRGB) == expected
                && window.backgroundColor.usingColorSpace(.sRGB) == expected
        }
        return matches
    }
}

extension PrismTerminalView {
    func cellColor(_ key: NSAttributedString.Key, at index: Int) throws -> NSColor {
        let text = attributedString()
        try #require((0..<text.length).contains(index))
        let color = try #require(text.attribute(key, at: index, effectiveRange: nil) as? NSColor)
        return try resolvedColor(color)
    }

    func resolvedColor(_ color: NSColor) throws -> NSColor {
        var result: NSColor?
        effectiveAppearance.performAsCurrentDrawingAppearance {
            result = color.usingColorSpace(.sRGB)
        }
        return try #require(result)
    }

    func expectDefaultColors(at index: Int, theme: TerminalTheme) throws {
        let ink = try cellColor(.foregroundColor, at: index)
        let fill = try cellColor(.backgroundColor, at: index)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            #expect(ink == theme.foregroundColor.usingColorSpace(.sRGB))
            #expect(fill == theme.backgroundColor.usingColorSpace(.sRGB))
        }
    }
}

private let indexedColorFixture = shellFixture(
    #"""
    stty -echo || exit
    printf '\033]4;1;#123456\007\033[31mI\033[38;2;1;2;3mT\033[0m\n'
    IFS= read -r line || exit
    printf '\033]10;#2468AC\007\033]11;#123456\007\033]110\007\033]111\007'
    printf 'reset-done\n'
    IFS= read -r line
    """#)
