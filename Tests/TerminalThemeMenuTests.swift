import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func themeMenuRepaintsReversedBackgroundWithAShellOverride() async throws {
        let app = AppFixture(reversedBackgroundFixture)
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        let window = try #require(terminal.window)
        try await waitFor("the reversed default foreground in the window chrome") {
            window.backgroundColor.usingColorSpace(.sRGB)
                == TerminalTheme.moonRabbit.foregroundColor.usingColorSpace(.sRGB)
        }

        let theme = TerminalTheme.mercuryMist
        try selectTheme(theme, in: themeMenu(in: app))
        let foreground = theme.foregroundColor.usingColorSpace(.sRGB)
        #expect(window.backgroundColor.usingColorSpace(.sRGB) == foreground)
        let layerColor = try #require(terminal.layer?.backgroundColor)
        #expect(NSColor(cgColor: layerColor)?.usingColorSpace(.sRGB) == foreground)

        terminal.send(txt: "restore\n")
        let restored = NSColor(srgbRed: 36 / 255, green: 104 / 255, blue: 172 / 255, alpha: 1)
        try await waitFor("the shell background after turning off reverse video") {
            window.backgroundColor.usingColorSpace(.sRGB) == restored
        }
    }

    private var reversedBackgroundFixture: ShellLaunchPlan {
        shellFixture(
            #"""
            printf '\033]11;#2468AC\007\033[?5h'
            IFS= read -r line || exit
            printf '\033[?5l'
            IFS= read -r line
            """#)
    }

    @Test
    func themeMenuRestoresItsSelectionAndPaletteAcrossLaunches() throws {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        migrateLegacyTheme(into: defaults)
        do {
            let app = AppFixture(shellFixture("IFS= read -r line"), defaults: defaults)
            defer { app.close() }
            let menu = try themeMenu(in: app)
            #expect(menu.items.map(\.title) == TerminalTheme.allCases.map(\.title))
            try expectSelectedTheme(.mercuryMist, in: app)
            for theme in TerminalTheme.allCases {
                try selectTheme(theme, in: menu)
                try expectSelectedTheme(theme, in: app)
            }
            try selectTheme(.jupiterClover, in: menu)
            #expect(defaults.string(forKey: "terminalTheme") == "jupiterClover")
        }
        let reopened = AppFixture(
            shellFixture("IFS= read -r line"),
            defaults: AppFixture.isolatedDefaults(suiteName: suite))
        defer { reopened.close() }
        try expectSelectedTheme(.jupiterClover, in: reopened)
    }

    private func migrateLegacyTheme(into defaults: UserDefaults) {
        let suite = UUID().uuidString
        let legacy = AppFixture.isolatedDefaults(suiteName: suite)
        defer { legacy.removePersistentDomain(forName: suite) }
        legacy.set("mercuryMist", forKey: "terminalTheme")
        TerminalThemePreference.migrateLegacySelection(in: defaults, from: suite)
        legacy.set("venusRibbon", forKey: "terminalTheme")
        TerminalThemePreference.migrateLegacySelection(in: defaults, from: suite)
        #expect(defaults.string(forKey: "terminalTheme") == "mercuryMist")
    }

    @Test
    func changingThemeRecolorsExistingWindowsAndSplitPanes() throws {
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = AppFixture(shellFixture("IFS= read -r line"), defaults: defaults)
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let left = first.terminal
        let right = try app.splitRight(in: first)
        defaults.set("mercuryMist", forKey: "terminalTheme")
        app.delegate.newWindow(nil)
        let second = try #require(app.delegate.controllers.last)
        expectPalette(.mercuryMist, in: second.terminal)
        let menu = try themeMenu(in: app)
        try selectTheme(.mercuryMist, in: menu)
        for terminal in [left, right, second.terminal] { expectPalette(.mercuryMist, in: terminal) }
        #expect(checkedThemes(in: menu) == ["Mercury Mist"])
        try expectNewWindowsAndPanes(in: app, with: .mercuryMist)
    }

    private func expectNewWindowsAndPanes(in app: AppFixture, with theme: TerminalTheme) throws {
        app.delegate.newWindow(nil)
        let controller = try #require(app.delegate.controllers.last)
        expectPalette(theme, in: controller.terminal)
        let source = try #require(controller.window)
        try app.press("t", keyCode: 17, in: source)
        let tab = try #require(app.delegate.controllers.last)
        #expect(source.tabGroup?.selectedWindow === tab.window)
        expectPalette(theme, in: tab.terminal)
        let split = try app.splitRight(in: tab)
        expectPalette(theme, in: split)
    }

    private func expectSelectedTheme(_ theme: TerminalTheme, in app: AppFixture) throws {
        let menu = try themeMenu(in: app)
        #expect(checkedThemes(in: menu) == [theme.title])
        let controller = try #require(app.delegate.controllers.first)
        expectPalette(theme, in: controller.terminal)
    }

    private func expectPalette(_ theme: TerminalTheme, in terminal: LocalProcessTerminalView) {
        terminal.effectiveAppearance.performAsCurrentDrawingAppearance {
            let background = terminal.nativeBackgroundColor.usingColorSpace(.sRGB)
            let foreground = terminal.nativeForegroundColor.usingColorSpace(.sRGB)
            #expect(background == theme.backgroundColor.usingColorSpace(.sRGB))
            #expect(foreground == theme.foregroundColor.usingColorSpace(.sRGB))
        }
    }

    private func themeMenu(in app: AppFixture) throws -> NSMenu {
        let view = app.application.mainMenu?.item(withTitle: "View")?.submenu
        return try #require(view?.item(withTitle: "Theme")?.submenu)
    }

    private func checkedThemes(in menu: NSMenu) -> [String] {
        menu.items.filter { $0.state == .on }.map(\.title)
    }

    private func selectTheme(_ theme: TerminalTheme, in menu: NSMenu) throws {
        let item = try #require(menu.item(withTitle: theme.title))
        menu.performActionForItem(at: menu.index(of: item))
    }
}
