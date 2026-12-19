// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func newTabUsesTheMainTerminalWhileAUtilityWindowHasFocus() throws {
        let sessions = CompositionSessions(directory: "/private/var")
        let app = AppFixture(shellFixture(""), makeSession: sessions.make)
        defer { app.close() }
        let window = try #require(app.delegate.controllers.first?.window)
        let panel = makeUtilityWindow()
        defer { panel.close() }
        show(panel, above: window, in: app)

        try app.press("t", keyCode: 17, in: panel)
        let tab = try #require(app.delegate.controllers.last?.window)
        #expect(tab !== window && window.tabGroup?.selectedWindow === tab)
        #expect(sessions.created.last?.launchPlan?.directory == "/private/var")
    }

    @Test
    func closeShortcutClosesTheUtilityWindowWithoutClosingTheTerminal() async throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let panel = makeUtilityWindow()
        defer { panel.close() }
        show(panel, above: window, in: app)

        try app.press("w", keyCode: 13, in: panel)
        try await waitFor("the utility window to close") { !panel.isVisible }
        #expect(controller.window?.isVisible == true)
        #expect(controller.terminal.process.running)
    }

    private func makeUtilityWindow() -> NSWindow {
        let panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 200),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        return panel
    }

    private func show(_ panel: NSWindow, above window: NSWindow, in app: AppFixture) {
        // Supply AppKit's window ordering without depending on desktop activation.
        app.delegate.windowSelection = {
            TerminalWindowSelection(key: panel, main: window, ordered: [panel, window])
        }
    }

    @Test
    func textZoomUsesTheFrontmostTerminalWhenKeyAndMainWindowsAreNonterminal() throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        app.delegate.newWindow(nil)
        let front = try #require(app.delegate.controllers.last)
        try #require(front !== first)
        let utility = makeUtilityWindow()
        defer { utility.close() }
        let frontWindow = try #require(front.window)
        let firstWindow = try #require(first.window)
        app.delegate.windowSelection = {
            TerminalWindowSelection(
                key: utility, main: utility, ordered: [utility, frontWindow, firstWindow])
        }

        try app.press("=", keyCode: 24, in: utility)
        #expect(front.terminal.font.pointSize == 14)
        #expect(first.terminal.font.pointSize == 13)
    }

    @Test(arguments: [false, true])
    func paneCommandsStayDisabledUntilModalWorkFinishes(pendingClosePrompt: Bool) async throws {
        let presenter = ClosePresenterFixture()
        let app = AppFixture(commandMenuShell, closeConfirmation: presenter.confirmation)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = controller.terminal
        try await waitFor("the command history fixture") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains("history-ready")
        }
        let items = try paneCommandItems(in: app.application)
        let modal = try presentPaneCommandModal(
            in: window, presenter: presenter, pendingClosePrompt: pendingClosePrompt)
        defer { if let modal, window.attachedSheet === modal { window.endSheet(modal) } }
        app.delegate.windowSelection = {
            TerminalWindowSelection(key: window.attachedSheet, main: nil, ordered: [window])
        }

        try expectCommandsBlocked(items, in: app.application, terminal: terminal)
        try await dismissPaneCommandModal(modal, from: window, presenter: presenter)
        try expectCommandsAvailable(items, terminal: terminal)
    }

    private var commandMenuShell: ShellLaunchPlan {
        shellFixture(
            #"""
            printf '\033]133;A\007prompt> \033]133;B\007command\n'
            printf '\033]133;C\007command-output\n\033]133;D;0\007'
            printf '\033]133;A\007history-ready\n'
            IFS= read -r line
            """#)
    }

    private func paneCommandItems(in application: NSApplication) throws -> [NSMenuItem] {
        let menu = try #require(application.mainMenu)
        let view = try #require(menu.item(withTitle: "View")?.submenu)
        let edit = try #require(menu.item(withTitle: "Edit")?.submenu)
        let file = try #require(menu.item(withTitle: "File")?.submenu)
        let find = try #require(edit.item(withTitle: "Find")?.submenu)
        return try [
            #require(view.item(withTitle: "Increase Text Size")),
            #require(view.item(withTitle: "Select Last Command Output")),
            #require(find.item(withTitle: "Find…")),
            #require(file.item(withTitle: "Close")),
        ]
    }

    func presentPaneCommandModal(
        in window: NSWindow, presenter: ClosePresenterFixture, pendingClosePrompt: Bool
    ) throws -> NSWindow? {
        if pendingClosePrompt {
            presenter.confirmation.ask(.quit(1), in: nil) { _ in }
            #expect(presenter.confirmation.pendingPrompt == .quit(1))
            #expect(window.attachedSheet == nil)
            return nil
        }
        let alert = NSAlert()
        alert.messageText = "Modal test"
        alert.beginSheetModal(for: window, completionHandler: nil)
        let sheet = try #require(window.attachedSheet)
        return sheet
    }

    func dismissPaneCommandModal(
        _ sheet: NSWindow?, from window: NSWindow, presenter: ClosePresenterFixture
    ) async throws {
        if let sheet {
            window.endSheet(sheet)
            try await waitFor("the sheet to close") { window.attachedSheet == nil }
        } else {
            try presenter.takeReply()(false)
        }
    }

    private func expectCommandsBlocked(
        _ items: [NSMenuItem], in application: NSApplication, terminal: LocalProcessTerminalView
    ) throws {
        for item in items {
            item.menu?.update()
            #expect(!item.isEnabled)
            let action = try #require(item.action)
            // Dispatch directly to test the action guard even if AppKit validated it earlier.
            try #require(application.sendAction(action, to: item.target, from: item))
        }
        #expect(terminal.font.pointSize == 13)
        #expect(terminal.getSelection() == nil)
        #expect(!terminal.subviews.contains { $0 is TerminalFindControls && !$0.isHidden })
        #expect(terminal.window?.isVisible == true)
    }

    private func expectCommandsAvailable(_ items: [NSMenuItem], terminal: LocalProcessTerminalView)
        throws
    {
        for item in items {
            let menu = try #require(item.menu)
            menu.update()
            try #require(item.isEnabled)
            if item.title != "Close" { menu.performActionForItem(at: menu.index(of: item)) }
        }
        #expect(terminal.font.pointSize == 14)
        #expect(terminal.getSelection() == "command-output")
        #expect(terminal.subviews.contains { $0 is TerminalFindControls && !$0.isHidden })
    }
}

extension TerminalWindowTests {
    @Test(arguments: [true, false])
    func closeWithoutAKeyWindowRespectsTheFrontReader(hasMain: Bool) throws {
        let sessions = CompositionSessions()
        let app = AppFixture(shellFixture(""), makeSession: sessions.make)
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first)
        let window = try #require(terminal.window)
        let reader = TerminalReadingWindow(
            text: "kept", log: TerminalRuntimeLog(defaults: AppFixture.isolatedDefaults()))
        app.delegate.readers.present(reader)
        defer { reader.close() }
        let selection = TerminalWindowSelection(
            key: nil, main: hasMain ? reader : nil, ordered: [reader, window])
        app.delegate.windowSelection = { selection }
        #expect(app.delegate.activeController == nil)
        // Workspace restoration still needs the frontmost terminal behind the reader.
        #expect(selection.frontController(in: app.delegate.controllers) === terminal)
        try #require(app.delegate.canCloseFromMenu)
        app.delegate.closeFromMenu(nil)
        #expect(app.delegate.readers.windows.isEmpty)
        #expect(sessions.created.first?.closeCalls == 0)
        #expect(window.isVisible)
    }

    @Test
    func utilityAboveReaderDoesNotEnableCommandsOnAnotherTerminal() throws {
        let sessions = CompositionSessions()
        let app = AppFixture(shellFixture(""), makeSession: sessions.make)
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first)
        let window = try #require(terminal.window)
        let reader = TerminalReadingWindow(
            text: "kept", log: TerminalRuntimeLog(defaults: AppFixture.isolatedDefaults()))
        let utility = makeUtilityWindow()
        defer {
            utility.close()
            reader.close()
        }
        let above = TerminalWindowSelection(
            key: utility, main: reader, ordered: [utility, reader, window])
        app.delegate.windowSelection = { above }
        #expect(app.delegate.activeController == nil)
        let find = try #require(app.delegate.makeFindMenu().item(withTitle: "Find…"))
        #expect(!app.delegate.validateMenuItem(find))
        let focused = TerminalWindowSelection(key: window, main: reader, ordered: [reader, window])
        #expect(app.delegate.activeController(in: focused) === terminal)
    }
}
