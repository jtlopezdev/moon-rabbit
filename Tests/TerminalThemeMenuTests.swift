import QuartzCore
import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [true, false])
    func themeMenuOverProgramBackground(reversed: Bool) async throws {
        let plan = reversed ? reversedBackgroundFixture : .waitingForInput
        let (app, controller, window) = try HostedCommandWindow(plan).openWindow()
        let terminal = controller.terminal
        let fixed = NSColor(srgbRed: 36 / 255, green: 104 / 255, blue: 172 / 255, alpha: 1)
        if !reversed { terminal.feed(text: "\u{1b}]11;#2468AC\u{7}") }
        try await eventually(
            window.backgroundColor.usingColorSpace(.sRGB),
            equals: reversed
                ? TerminalTheme.moonRabbit.foregroundColor.usingColorSpace(.sRGB) : fixed)
        let backing = try window.expectTitlebarBackground(.moonRabbit)
        let layer = reversed ? nil : try isolateTitlebar(backing, in: app)
        try app.selectTheme(.mercuryMist)
        if reversed {
            try window.expectTitlebarBackground(.mercuryMist)
            let foreground = TerminalTheme.mercuryMist.foregroundColor.usingColorSpace(.sRGB)
            #expect(window.backgroundColor.usingColorSpace(.sRGB) == foreground)
            let color = try #require(terminal.layer?.backgroundColor)
            #expect(NSColor(cgColor: color)?.usingColorSpace(.sRGB) == foreground)
            terminal.send(txt: "restore\n")
            try await eventually(window.backgroundColor.usingColorSpace(.sRGB), equals: fixed)
        } else {
            #expect(window.backgroundColor.usingColorSpace(.sRGB) == fixed)
            #expect(layer?.needsDisplay() == true)
        }
        try window.expectTitlebarBackground(.mercuryMist)
    }

    private func isolateTitlebar(_ backing: NSView, in app: HostedCommandWindow) throws -> CALayer {
        let layer = try cleanLayer(of: backing, in: app.window)
        try app.selectTheme(.moonRabbit)
        #expect(!layer.needsDisplay())
        return layer
    }

    // Hidden windows need an explicit layer to test invalidation after a completed draw.
    func cleanLayer(of view: NSView, in window: NSWindow) throws -> CALayer {
        view.wantsLayer = true
        window.display()
        let layer = try #require(view.layer)
        layer.displayIfNeeded()
        try #require(!layer.needsDisplay())
        return layer
    }

    @Test
    func themeMenuRestoresItsSelectionAndPaletteAcrossLaunches() throws {
        let (suite, defaults) = privateDefaults()
        migrateLegacyTheme(into: defaults)
        do {
            let app = try HostedCommandWindow(.waitingForInput, defaults: defaults)
            defer { app.close() }
            let menu = try app.themeMenu()
            #expect(menu.items.map(\.title) == TerminalTheme.allCases.map(\.title))
            try expectSelectedTheme(.mercuryMist, in: app)
            for theme in TerminalTheme.allCases {
                try app.selectTheme(theme)
                try expectSelectedTheme(theme, in: app)
            }
            try app.selectTheme(.jupiterClover)
            #expect(defaults.string(forKey: "terminalTheme") == "jupiterClover")
        }
        let reopened = try HostedCommandWindow(
            .waitingForInput,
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
        let defaults = privateDefaults().defaults
        let (app, _, _, left, right) = try AppFixture(.waitingForInput, defaults: defaults)
            .openSplit()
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
        let tab = try app.open(.newTab, in: source)
        #expect(source.tabGroup?.selectedWindow === tab.window)
        expectPalette(theme, in: tab.terminal)
        let split = try app.splitRight(in: tab)
        expectPalette(theme, in: split)
    }

    private func expectSelectedTheme(_ theme: TerminalTheme, in app: HostedCommandWindow) throws {
        let menu = try app.themeMenu()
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
        let (app, first) = try AppFixture(ProgramBadgeFixture.shell).openController()
        let window = try #require(first.terminalWindow)
        let second = try await openProgramBadgeTestTab(from: window, in: app)
        let selected = try #require(second.window)
        let menu = try themeMenu(in: app)
        first.terminal.send(txt: "blocked\n")
        let view = try await window.awaitVisibleBadge("Needs Input", shownIn: selected)
        let badge = try #require(view as? TerminalTabBadge)
        try expectMark(badge, pixels: .needsInput, label: "Needs Input")
        try expectBadgeThemes(badge, on: window, in: menu, ink: \.attentionColor)

        first.terminal.send(txt: "done\n")
        let result = try await window.awaitVisibleBadge("Result Ready", shownIn: selected)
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
}

private let reversedBackgroundFixture = shellFixture(
    #"""
    printf '\033]11;#2468AC\007\033[?5h'
    IFS= read -r line || exit
    printf '\033[?5l'
    IFS= read -r line
    """#)

extension HostedCommandWindow {
    fileprivate func themeMenu() throws -> NSMenu {
        try #require(item("Theme", in: "View").submenu)
    }

    fileprivate func selectTheme(_ theme: TerminalTheme) throws {
        let item = try #require(themeMenu().item(withTitle: theme.title))
        try prepared.menuItem(item, in: root, target: delegate).activate {
            window.theme == theme && item.state == .on
        }
    }
}

@MainActor
func selectTheme(_ theme: TerminalTheme, in menu: NSMenu) throws {
    try menu.choose(theme.title)
}
