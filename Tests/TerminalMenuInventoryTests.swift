// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func everyDelegateMenuActionHasAnExplicitModalExpectation() throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let window = try #require(app.delegate.controllers.first?.window)
        let menu = try #require(app.application.mainMenu)
        let expectations = modalMenuExpectations
        let delegateItems = menuItems(in: menu).filter { $0.target === app.delegate }
        expectClassifiedActions(delegateItems, expectations: expectations)

        let alert = NSAlert()
        alert.beginSheetModal(for: window, completionHandler: nil)
        let sheet = try #require(window.attachedSheet)
        defer { window.endSheet(sheet) }
        app.delegate.windowSelection = {
            TerminalWindowSelection(key: sheet, main: window, ordered: [window])
        }
        for item in delegateItems {
            let selector = NSStringFromSelector(try #require(item.action))
            guard let enabled = expectations[selector] else { continue }
            item.menu?.update()
            #expect(app.delegate.validateMenuItem(item) == enabled, "\(selector) (\(item.title))")
            if !item.isHidden { #expect(item.isEnabled == enabled, "\(selector) (\(item.title))") }
        }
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

    private var modalMenuExpectations: [String: Bool] {
        [
            "showAboutMoonRabbit:": true,
            "newWindow:": true,
            "chooseTheme:": true,
            "enableDesktopNotifications:": true,
            "jumpToNextNeedsInput:": true,  // Its destination can be in another window.
            "newWindowForTab:": false,
            "splitPane:": false,
            "closeFromMenu:": false,
            "exportScrollback:": false,
            "clearScrollback:": false,
            "findInTerminal:": false,
            "useSelectionForFind:": false,
            "zoomTerminalText:": false,
            "toggleOptionAsMeta:": false,
            "navigateTerminalHistory:": false,
            "focusOtherPane:": false,
            "selectNumberedTab:": false,
            "renameTab:": false,
        ]
    }

    private func menuItems(in menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { item in
            [item] + (item.submenu.map { menuItems(in: $0) } ?? [])
        }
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
        if let sheet {
            window.endSheet(sheet)
            try await waitFor("the sheet to close") { window.attachedSheet == nil }
        } else {
            try presenter.takeReply()(false)
        }
        try app.press("t", keyCode: 17, in: window)
        let tab = try #require(app.delegate.controllers.last?.window)
        #expect(tab !== window && window.tabGroup?.selectedWindow === tab)
        #expect(sessions.created.last?.launchPlan?.directory == "/private/var")
    }

    private func configureNewTabTest(in app: AppFixture) throws -> (NSWindow, NSMenuItem) {
        let window = try #require(app.delegate.controllers.first?.window)
        app.delegate.windowSelection = {
            TerminalWindowSelection(
                key: window.attachedSheet ?? window, main: window, ordered: [window])
        }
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
