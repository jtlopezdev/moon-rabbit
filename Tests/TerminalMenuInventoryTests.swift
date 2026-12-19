// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [false, true], [false, true])
    func everyDelegateMenuActionHasAnExplicitModalExpectation(
        pendingClosePrompt: Bool, hasSplit: Bool
    ) async throws {
        let presenter = ClosePresenterFixture()
        let app = AppFixture(menuInventoryShell, closeConfirmation: presenter.confirmation)
        defer { app.close() }
        let window = try await prepareMenuInventory(in: app, hasSplit: hasSplit)
        let menu = try #require(app.application.mainMenu)
        let items = menuItems(in: menu).filter { $0.target === app.delegate }
        let expectations = modalMenuExpectations(pendingClosePrompt: pendingClosePrompt)
        expectClassifiedActions(items, expectations: expectations)
        try expectMenuAvailability(items, in: app) { selector, item in
            self.availableBeforeModal(selector, item: item, hasSplit: hasSplit)
        }

        let sheet = try presentPaneCommandModal(
            in: window, presenter: presenter, pendingClosePrompt: pendingClosePrompt)
        defer { if let sheet, window.attachedSheet === sheet { window.endSheet(sheet) } }
        try expectMenuAvailability(items, in: app) { selector, _ in
            expectations[selector]
        }
        try expectNumberedTabActionBlocked(items, from: window, in: app)
        try await dismissPaneCommandModal(sheet, from: window, presenter: presenter)
        try expectMenuAvailability(items, in: app) { selector, item in
            self.availableBeforeModal(selector, item: item, hasSplit: hasSplit)
        }
    }

    private var menuInventoryShell: ShellLaunchPlan {
        shellFixture(
            #"""
            i=0
            while [ "$i" -lt 100 ]; do
                printf 'history %s\n' "$i"
                i=$((i + 1))
            done
            printf 'modal menu ready\n'
            IFS= read -r line
            """#)
    }

    private func prepareMenuInventory(in app: AppFixture, hasSplit: Bool) async throws -> NSWindow {
        let firstWindow = try #require(app.delegate.controllers.first?.window)
        selectMenuSource(firstWindow, in: app)
        try app.press("t", keyCode: 17, in: firstWindow)
        let current = try #require(app.delegate.controllers.last)
        let window = try #require(current.window)
        try #require(window !== firstWindow && window.tabGroup?.selectedWindow === window)
        selectMenuSource(window, in: app)
        let terminal = try hasSplit ? app.splitRight(in: current) : current.terminal
        try #require(window.makeFirstResponder(terminal))
        try await waitFor("the focused child to create scrollback and selectable text") {
            terminal.canScroll
                && terminal.visibleRowsText(0..<terminal.terminalDimensions.rows)
                    .contains("modal menu ready")
        }
        terminal.selectAll(nil)
        terminal.scroll(toPosition: 0)
        try #require(terminal.getSelection()?.contains("modal menu ready") == true)
        return window
    }

    func selectMenuSource(_ window: NSWindow, in app: AppFixture) {
        app.delegate.windowSelection = {
            TerminalWindowSelection(
                key: window.attachedSheet ?? window, main: window, ordered: [window])
        }
    }

    private func availableBeforeModal(_ selector: String, item: NSMenuItem, hasSplit: Bool) -> Bool
    {
        switch selector {
        case "splitPane:": !hasSplit
        case "focusOtherPane:", "resizePane:": hasSplit
        case "selectNumberedTab:": [1, 2, 9].contains(item.tag)
        default: true
        }
    }

    private func expectMenuAvailability(
        _ items: [NSMenuItem], in app: AppFixture,
        enabled: (String, NSMenuItem) -> Bool?
    ) throws {
        for item in items {
            let selector = NSStringFromSelector(try #require(item.action))
            guard let expected = enabled(selector, item) else { continue }
            item.menu?.update()
            #expect(app.delegate.validateMenuItem(item) == expected, "\(selector) (\(item.title))")
            if !item.isHidden {
                #expect(item.isEnabled == expected, "\(selector) (\(item.title))")
                #expect(item.isAccessibilityEnabled() == expected, "\(selector) (\(item.title))")
            }
        }
    }

    private func expectNumberedTabActionBlocked(
        _ items: [NSMenuItem], from window: NSWindow, in app: AppFixture
    ) throws {
        let group = try #require(window.tabGroup)
        try #require(group.selectedWindow === window)
        let destinationIndex = try #require(group.windows.firstIndex { $0 !== window })
        let item = try #require(
            items.first {
                $0.action.map(NSStringFromSelector) == "selectNumberedTab:"
                    && $0.tag == destinationIndex + 1
            })
        let action = try #require(item.action)
        try #require(app.application.sendAction(action, to: item.target, from: item))
        #expect(group.selectedWindow === window)
    }

    private func expectClassifiedActions(
        _ delegateItems: [NSMenuItem], expectations: [String: Bool]
    ) {
        let actions = Set(delegateItems.compactMap { $0.action.map(NSStringFromSelector) })
        #expect(
            actions.subtracting(expectations.keys).isEmpty,
            "Unclassified menu actions: \(actions.subtracting(expectations.keys))")
        #expect(
            Set(expectations.keys).subtracting(actions).isEmpty,
            "Expected menu actions missing: \(Set(expectations.keys).subtracting(actions))")
    }

    private func modalMenuExpectations(pendingClosePrompt: Bool) -> [String: Bool] {
        [
            "showAboutMoonRabbit:": true,
            "newWindow:": true,
            "chooseTheme:": true,
            "enableDesktopNotifications:": true,
            "jumpToNextNeedsInput:": !pendingClosePrompt,
            "showPanePicker:": !pendingClosePrompt,
            "newWindowForTab:": false,
            "splitPane:": false,
            "closeFromMenu:": false,
            "exportScrollback:": false,
            "insertFilePaths:": false,
            "clearScrollback:": false,
            "findInTerminal:": false,
            "useSelectionForFind:": false,
            "zoomTerminalText:": false,
            "toggleOptionAsMeta:": false,
            "navigateTerminalHistory:": false,
            "focusOtherPane:": false,
            "resizePane:": false,
            "selectNumberedTab:": false,
            "renameTab:": false,
        ]
    }

    func menuItems(in menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { item in
            [item] + (item.submenu.map { menuItems(in: $0) } ?? [])
        }
    }

    @Test
    func switchPaneAvailabilityRecoversWhenANewWindowOpens() throws {
        let sessions = CompositionSessions()
        let app = AppFixture(shellFixture(""), makeSession: sessions.make)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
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

    @Test(arguments: [false, true])
    func newTabWaitsForTheTerminalSheetOrPendingClosePrompt(pendingClosePrompt: Bool) async throws {
        let presenter = ClosePresenterFixture()
        let sessions = CompositionSessions(directory: "/private/var")
        let app = AppFixture(
            shellFixture(""), closeConfirmation: presenter.confirmation, makeSession: sessions.make)
        defer { app.close() }
        let (window, newTab) = try configureNewTabTest(in: app)
        let sheet = try presentPaneCommandModal(
            in: window, presenter: presenter, pendingClosePrompt: pendingClosePrompt)
        defer { if let sheet, window.attachedSheet === sheet { window.endSheet(sheet) } }

        try expectNewTabBlocked(newTab, in: app)
        #expect(sessions.created.count == 1)
        try await dismissPaneCommandModal(sheet, from: window, presenter: presenter)
        try app.press("t", keyCode: 17, in: window)
        let tab = try #require(app.delegate.controllers.last?.window)
        #expect(tab !== window && window.tabGroup?.selectedWindow === tab)
        #expect(sessions.created.last?.launchPlan?.directory == "/private/var")
    }

    private func configureNewTabTest(in app: AppFixture) throws -> (NSWindow, NSMenuItem) {
        let window = try #require(app.delegate.controllers.first?.window)
        selectMenuSource(window, in: app)
        let menu = try #require(app.application.mainMenu)
        let item = try #require(
            menuItems(in: menu).first {
                $0.action == #selector(TerminalApplicationDelegate.newWindowForTab(_:))
            })
        item.menu?.update()
        try #require(item.isEnabled)
        return (window, item)
    }

    private func expectNewTabBlocked(_ item: NSMenuItem, in app: AppFixture) throws {
        item.menu?.update()
        #expect(!item.isEnabled)
        try #require(
            app.application.sendAction(
                try #require(item.action), to: item.target, from: item))
        try #require(app.delegate.controllers.count == 1)
    }
}
