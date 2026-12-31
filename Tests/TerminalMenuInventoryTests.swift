// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    // The full action inventory is the specification. Each rule generates checks
    // for validation, visible state and accessibility before, during and after each modal.
    enum Availability {
        case global, outsideQuit, terminal, single, split, numbered

        func enabled(tag: Int, split: Bool, modal: PaneModal?) -> Bool {
            if let modal { return self == .global || (self == .outsideQuit && modal == .sheet) }
            switch self {
            case .single: return !split
            case .split: return split
            case .numbered: return [1, 2, 9].contains(tag)
            default: return true
            }
        }
    }

    private var menuRules: [String: Availability] {
        let groups: [(Availability, [String])] = [
            (
                .global,
                ["showAboutMoonRabbit", "newWindow", "chooseTheme", "enableDesktopNotifications"]
            ),
            (.outsideQuit, ["jumpToNextNeedsInput", "showPanePicker"]),
            (.single, ["splitPane"]), (.split, ["focusOtherPane", "resizePane"]),
            (.numbered, ["selectNumberedTab"]),
            (
                .terminal,
                [
                    "newWindowForTab", "closeFromMenu", "exportScrollback", "insertFilePaths",
                    "clearScrollback", "findInTerminal", "useSelectionForFind", "zoomTerminalText",
                    "toggleOptionAsMeta", "navigateTerminalHistory", "renameTab",
                ]
            ),
        ]
        return Dictionary(
            uniqueKeysWithValues: groups.flatMap { rule, actions in
                actions.map { ($0 + ":", rule) }
            })
    }

    @Test(arguments: PaneModal.allCases, [false, true])
    func delegateMenuAvailability(modal: PaneModal, split: Bool) async throws {
        let presenter = ClosePresenterFixture()
        let app = AppFixture(menuInventoryShell, closeConfirmation: presenter.confirmation).scoped()
        let window = try await app.prepareMenuInventory(hasSplit: split)
        let menu = try #require(app.application.mainMenu)
        let items = menuItems(in: menu).filter { $0.target === app.delegate }
        let rules = menuRules
        let actions = Set(items.compactMap { $0.action.map(NSStringFromSelector) })
        #expect(actions == Set(rules.keys))
        try check(items, in: app, split: split, modal: nil)
        try await withModal(modal, in: window, presenter: presenter) {
            try check(items, in: app, split: split, modal: modal)
            try app.expectNumberedTabActionBlocked(items, from: window)
        }
        try check(items, in: app, split: split, modal: nil)
    }

    private func check(
        _ items: [NSMenuItem], in app: AppFixture, split: Bool, modal phase: PaneModal?
    ) throws {
        let rules = menuRules
        for item in items {
            let selector = NSStringFromSelector(try #require(item.action))
            let rule = try #require(rules[selector])
            let expected = rule.enabled(tag: item.tag, split: split, modal: phase)
            item.menu?.update()
            #expect(app.delegate.validateMenuItem(item) == expected, "\(selector) (\(item.title))")
            if !item.isHidden {
                #expect(item.isEnabled == expected, "\(selector) (\(item.title))")
                #expect(item.isAccessibilityEnabled() == expected, "\(selector) (\(item.title))")
            }
        }
    }

    func menuItems(in menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { item in
            [item] + (item.submenu.map { menuItems(in: $0) } ?? [])
        }
    }

    @Test
    func switchPaneAvailabilityRecoversWhenANewWindowOpens() throws {
        let sessions = CompositionSessions()
        let (app, controller) = try AppFixture(.emptyScript, makeSession: sessions.make)
            .openController()
        let windowMenu = try #require(app.application.windowsMenu)
        let picker = try #require(windowMenu.item(withTitle: "Switch Pane…"))
        let jump = try #require(windowMenu.item(withTitle: "Jump to Next Needs Input"))
        let file = try #require(app.application.mainMenu?.item(withTitle: "File")?.submenu)
        let newWindow = try #require(file.item(withTitle: "New Window"))

        windowMenu.update()
        try #require(picker.isEnabled)
        controller.closeSession()
        windowMenu.update()
        try #require(controller.window?.isVisible == true)
        #expect(!picker.isEnabled)
        #expect(jump.isEnabled)

        file.update()
        try #require(newWindow.isEnabled)
        file.performActionForItem(at: file.index(of: newWindow))
        try #require(app.delegate.controllers.count == 2)
        #expect(app.delegate.controllers.last?.window?.isVisible == true)
        windowMenu.update()
        #expect(picker.isEnabled)
    }

    @Test(arguments: PaneModal.allCases)
    func newTabWaitsForModal(modal: PaneModal) async throws {
        let presenter = ClosePresenterFixture()
        let sessions = CompositionSessions(directory: "/private/var")
        let app = AppFixture(
            .emptyScript, closeConfirmation: presenter.confirmation, makeSession: sessions.make
        ).scoped()
        let (window, newTab) = try configureNewTabTest(in: app)
        try await withModal(modal, in: window, presenter: presenter) {
            try app.expectNewTabBlocked(newTab)
            #expect(sessions.created.count == 1)
        }
        let tab = try #require(app.open(.newTab, in: window).window)
        #expect(tab !== window && window.tabGroup?.selectedWindow === tab)
        #expect(sessions.created.last?.launchPlan?.directory == "/private/var")
    }

    private func configureNewTabTest(in app: AppFixture) throws -> (NSWindow, NSMenuItem) {
        let window = try #require(app.delegate.controllers.first?.window)
        app.selectMenuSource(window)
        let menu = try #require(app.application.mainMenu)
        let item = try #require(
            menuItems(in: menu).first {
                $0.action == #selector(TerminalApplicationDelegate.newWindowForTab(_:))
            })
        item.menu?.update()
        try #require(item.isEnabled)
        return (window, item)
    }
}

private let menuInventoryShell = shellFixture(
    #"""
    printf '\033]133;A\007'
    i=0
    while [ "$i" -lt 100 ]; do
        printf 'history %s\n' "$i"
        i=$((i + 1))
    done
    printf 'modal menu ready\n'
    IFS= read -r line
    """#)

extension AppFixture {
    fileprivate func prepareMenuInventory(hasSplit: Bool) async throws -> NSWindow {
        let firstWindow = try #require(delegate.controllers.first?.window)
        selectMenuSource(firstWindow)
        let current = try open(.newTab, in: firstWindow)
        let window = try #require(current.window)
        try #require(window !== firstWindow && window.tabGroup?.selectedWindow === window)
        selectMenuSource(window)
        let terminal = try hasSplit ? splitRight(in: current) : current.terminal
        try #require(window.makeFirstResponder(terminal))
        try await eventually(
            terminal.session.hasScrollableHistory
                && terminal.visibleLines.contains("modal menu ready"))
        terminal.selectAll(nil)
        terminal.session.scroll(by: .max)
        try #require(terminal.selectedPlainText?.contains("modal menu ready") == true)
        try #require(terminal.selectedPlainText?.contains("history") == true)
        return window
    }

    func selectMenuSource(_ window: NSWindow) {
        delegate.windowSelection = {
            TerminalWindowSelection(
                key: window.attachedSheet ?? window, main: window, ordered: [window])
        }
    }

    fileprivate func expectNumberedTabActionBlocked(_ items: [NSMenuItem], from window: NSWindow)
        throws
    {
        let group = try #require(window.tabGroup)
        try #require(group.selectedWindow === window)
        let destinationIndex = try #require(group.windows.firstIndex { $0 !== window })
        let item = try #require(
            items.first {
                $0.action.map(NSStringFromSelector) == "selectNumberedTab:"
                    && $0.tag == destinationIndex + 1
            })
        try dispatch(item)
        #expect(group.selectedWindow === window)
    }

    fileprivate func expectNewTabBlocked(_ item: NSMenuItem) throws {
        item.menu?.update()
        #expect(!item.isEnabled)
        try dispatch(item)
        try #require(delegate.controllers.count == 1)
    }
}
