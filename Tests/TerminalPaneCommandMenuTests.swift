// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func newTabUsesTheMainTerminalWhileAUtilityWindowHasFocus() throws {
        let sessions = CompositionSessions(directory: "/private/var")
        let (app, _, window) = try AppFixture(.emptyScript, makeSession: sessions.make).openWindow()
        let panel = makeUtilityWindow().scoped()
        show(panel, above: window, in: app)

        let tab = try #require(app.open(.newTab, in: panel).window)
        #expect(tab !== window && window.tabGroup?.selectedWindow === tab)
        #expect(sessions.created.last?.launchPlan?.directory == "/private/var")
    }

    @Test
    func closeShortcutClosesTheUtilityWindowWithoutClosingTheTerminal() async throws {
        let (app, controller, window) = try AppFixture(.waitingForInput).openWindow()
        let panel = makeUtilityWindow().scoped()
        show(panel, above: window, in: app)

        try app.press(.close, in: panel)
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
        let (app, first) = try AppFixture(.waitingForInput).openController()
        app.delegate.newWindow(nil)
        let front = try #require(app.delegate.controllers.last)
        try #require(front !== first)
        let utility = makeUtilityWindow().scoped()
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

    @Test(arguments: PaneModal.allCases)
    func paneCommandsStayDisabledUntilModalWorkFinishes(modal: PaneModal) async throws {
        let presenter = ClosePresenterFixture()
        let (app, controller, window) = try AppFixture(
            commandMenuShell, closeConfirmation: presenter.confirmation
        ).openWindow()
        let terminal = controller.terminal
        try await terminal.expectVisibleLine("history-ready")
        let items = try [
            app.item("Increase Text Size", in: "View"),
            app.item("Select Last Command Output", in: "View"),
            app.item("Find…", in: "Find"), app.item("Close", in: "File"),
        ]
        try await withModal(modal, in: window, presenter: presenter) {
            app.delegate.windowSelection = {
                TerminalWindowSelection(key: window.attachedSheet, main: nil, ordered: [window])
            }
            try expectCommandsBlocked(items, in: app.application, terminal: terminal)
        }
        try expectCommandsAvailable(items, terminal: terminal)
    }

    enum PaneModal: CaseIterable { case sheet, pendingQuit }

    func withModal(
        _ modal: PaneModal, in window: NSWindow, presenter: ClosePresenterFixture,
        check: () throws -> Void
    ) async throws {
        if modal == .pendingQuit {
            presenter.confirmation.ask(.quit(1), in: nil) { _ in }
            #expect(presenter.confirmation.pendingPrompt == .quit(1))
            #expect(window.attachedSheet == nil)
            try check()
            try presenter.takeReply()(false)
        } else {
            let sheet = try blockInput(in: window, message: "Modal test")
            try check()
            window.endSheet(sheet)
            try await eventually(window.attachedSheet, equals: nil)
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
        let (app, terminal, window) = try AppFixture(.emptyScript, makeSession: sessions.make)
            .openWindow()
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
        let (app, terminal, window) = try AppFixture(.emptyScript, makeSession: sessions.make)
            .openWindow()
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

private let commandMenuShell = shellFixture(
    #"""
    printf '\033]133;A\007prompt> \033]133;B\007command\n'
    printf '\033]133;C\007command-output\n\033]133;D;0\007'
    printf '\033]133;A\007history-ready\n'
    IFS= read -r line
    """#)
