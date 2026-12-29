import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func themeMenuRepaintsReversedBackgroundWithAShellOverride() async throws {
        let app = try HostedCommandWindow(reversedBackgroundFixture)
        defer { app.close() }
        let terminal = app.controller.terminal
        let window = app.window
        try await waitFor("the reversed default foreground in the terminal margins") {
            window.backgroundColor.usingColorSpace(.sRGB)
                == TerminalTheme.moonRabbit.foregroundColor.usingColorSpace(.sRGB)
        }

        try expectTitlebarBackground(.moonRabbit, in: window)
        let theme = TerminalTheme.mercuryMist
        try selectTheme(theme, in: app)
        try expectTitlebarBackground(theme, in: window)
        let foreground = theme.foregroundColor.usingColorSpace(.sRGB)
        #expect(window.backgroundColor.usingColorSpace(.sRGB) == foreground)
        let layerColor = try #require(terminal.layer?.backgroundColor)
        #expect(NSColor(cgColor: layerColor)?.usingColorSpace(.sRGB) == foreground)

        terminal.send(txt: "restore\n")
        let restored = NSColor(srgbRed: 36 / 255, green: 104 / 255, blue: 172 / 255, alpha: 1)
        try await waitFor("the shell background after turning off reverse video") {
            window.backgroundColor.usingColorSpace(.sRGB) == restored
        }
        try expectTitlebarBackground(theme, in: window)
    }

    @Test
    func themeMenuInvalidatesTheTitlebarOverAFixedProgramBackground() async throws {
        let app = try HostedCommandWindow(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let controller = app.controller
        let window = app.window
        controller.terminal.feed(text: "\u{1b}]11;#2468AC\u{7}")
        let fixed = NSColor(srgbRed: 36 / 255, green: 104 / 255, blue: 172 / 255, alpha: 1)
        try await waitFor("the program background") {
            window.backgroundColor.usingColorSpace(.sRGB) == fixed
        }
        let backing = try expectTitlebarBackground(.moonRabbit, in: window)
        // Isolate this view's invalidation from the rest of the window.
        backing.wantsLayer = true
        window.display()
        let layer = try #require(backing.layer)
        layer.displayIfNeeded()
        try #require(!layer.needsDisplay())
        try selectTheme(.moonRabbit, in: app)
        #expect(!layer.needsDisplay())
        try selectTheme(.mercuryMist, in: app)
        #expect(window.backgroundColor.usingColorSpace(.sRGB) == fixed)
        #expect(layer.needsDisplay())
        try expectTitlebarBackground(.mercuryMist, in: window)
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
            let app = try HostedCommandWindow(shellFixture("IFS= read -r line"), defaults: defaults)
            defer { app.close() }
            let menu = try themeMenu(in: app)
            #expect(menu.items.map(\.title) == TerminalTheme.allCases.map(\.title))
            try expectSelectedTheme(.mercuryMist, in: app)
            for theme in TerminalTheme.allCases {
                try selectTheme(theme, in: app)
                try expectSelectedTheme(theme, in: app)
            }
            try selectTheme(.jupiterClover, in: app)
            #expect(defaults.string(forKey: "terminalTheme") == "jupiterClover")
        }
        let reopened = try HostedCommandWindow(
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

    private func themeMenu(in app: HostedCommandWindow) throws -> NSMenu {
        try #require(app.item("Theme", in: "View").submenu)
    }

    private func selectTheme(_ theme: TerminalTheme, in app: HostedCommandWindow) throws {
        let item = try #require(themeMenu(in: app).item(withTitle: theme.title))
        try app.prepared.menuItem(item, in: app.root, target: app.delegate).activate {
            app.window.theme == theme && item.state == .on
        }
    }

    private func expectSelectedTheme(_ theme: TerminalTheme, in app: HostedCommandWindow) throws {
        let menu = try themeMenu(in: app)
        #expect(checkedThemes(in: menu) == [theme.title])
        expectPalette(theme, in: app.controller.terminal)
    }

    private func expectPalette(_ theme: TerminalTheme, in terminal: LocalProcessTerminalView) {
        terminal.effectiveAppearance.performAsCurrentDrawingAppearance {
            let background = terminal.nativeBackgroundColor.usingColorSpace(.sRGB)
            let foreground = terminal.nativeForegroundColor.usingColorSpace(.sRGB)
            #expect(background == theme.backgroundColor.usingColorSpace(.sRGB))
            #expect(foreground == theme.foregroundColor.usingColorSpace(.sRGB))
        }
    }

    @Test
    func themeMenuRetintsTheLiveBadgeWithoutReplacingItsImage() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let window = try #require(first.terminalWindow)
        let second = try await openProgramBadgeTestTab(from: window, in: app)
        let selected = try #require(second.window)
        let menu = try themeMenu(in: app)
        first.terminal.send(txt: "blocked\n")
        let view = try await awaitVisibleBadge("Needs Input", on: window, shownIn: selected)
        let badge = try #require(view as? TerminalTabBadge)
        try expectMark(badge, pixels: .needsInput, label: "Needs Input")
        try expectBadgeThemes(badge, on: window, in: menu, ink: \.attentionColor)

        first.terminal.send(txt: "done\n")
        let result = try await awaitVisibleBadge("Result Ready", on: window, shownIn: selected)
        try #require(result === badge)
        try expectMark(badge, pixels: .resultReady, label: "Result Ready")
        try expectBadgeThemes(badge, on: window, in: menu, ink: \.accentColor)
    }

    private func expectBadgeThemes(
        _ badge: TerminalTabBadge, on window: TerminalWindow, in menu: NSMenu,
        ink: KeyPath<TerminalTheme, NSColor>
    ) throws {
        let image = try #require(badge.image)
        let label = try #require(badge.accessibilityLabel())
        let initial = window.theme[keyPath: ink].usingColorSpace(.sRGB)
        #expect(badge.contentTintColor?.usingColorSpace(.sRGB) == initial)
        for theme in TerminalTheme.allCases {
            try selectTheme(theme, in: menu)
            #expect(window.tab.accessoryView === badge)
            #expect(badge.image === image)
            #expect(badge.frame.size == NSSize(width: 14, height: 14))
            #expect(badge.toolTip == label)
            #expect(badge.accessibilityLabel() == label)
            #expect(badge.image?.accessibilityDescription == label)
            let color = theme[keyPath: ink].usingColorSpace(.sRGB)
            #expect(badge.contentTintColor?.usingColorSpace(.sRGB) == color)
        }
    }

    func themeMenu(in app: AppFixture) throws -> NSMenu {
        let view = app.application.mainMenu?.item(withTitle: "View")?.submenu
        return try #require(view?.item(withTitle: "Theme")?.submenu)
    }

    private func checkedThemes(in menu: NSMenu) -> [String] {
        menu.items.filter { $0.state == .on }.map(\.title)
    }

    func selectTheme(_ theme: TerminalTheme, in menu: NSMenu) throws {
        let item = try #require(menu.item(withTitle: theme.title))
        menu.performActionForItem(at: menu.index(of: item))
    }
}
