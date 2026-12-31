// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKitTesting
import SwiftTerm

@testable import MoonRabbit

/// Production commands and sessions without launching the delegate or installing a menu.
@MainActor
struct HostedCommandWindow: TestFixture {
    let delegate: TerminalApplicationDelegate
    let controller: TerminalWindowController
    let window: TerminalWindow
    let prepared: PreparedWindow
    let root: NSMenu
    private let boards: CommandPasteboards
    private let make: TerminalSessionFactory

    init(
        _ plan: ShellLaunchPlan, defaults: UserDefaults = AppFixture.isolatedDefaults(),
        configure: (TerminalApplicationDelegate) -> Void = { _ in },
        makeSession: TerminalSessionFactory? = nil
    ) throws {
        let boards = CommandPasteboards()
        let make = boards.factory(makeSession)
        self.boards = boards
        self.make = make
        delegate = TerminalApplicationDelegate(
            launchPlan: plan, defaults: defaults, makeSession: make)
        delegate.terminalAttention.requestDockAttention = {}
        configure(delegate)
        controller = delegate.makeTerminalTab(nil)
        do {
            try #require(delegate.beginRunning()?.isEmpty == true)
            window = try #require(controller.terminalWindow)
            prepared = try Self.mount(controller, in: window)
        } catch {
            controller.closeSession()
            controller.window?.close()
            boards.close()
            throw error
        }
        delegate.selectWindow(window)
        root = delegate.makeMenu(windowMenu: delegate.makeWindowMenu())
        controller.activePane.prepare(plan)
        controller.activePane.session.launch(plan)
    }

    private static func mount(_ owner: TerminalWindowController, in window: TerminalWindow) throws
        -> PreparedWindow
    {
        let prepared = try PreparedWindow(window)
        do {
            try #require(window.makeFirstResponder(owner.terminalView))
            try #require(window.firstResponder === owner.terminalView)
            return prepared
        } catch {
            prepared.host.close()
            throw error
        }
    }

    func close() {
        #expect(throws: Never.self) { try prepared.host.checkIsolation() }
        prepared.host.close()
        window.close()
        boards.close()
    }

    func split(_ direction: SplitDirection, launching job: ShellLaunchPlan? = nil) throws {
        let first = controller.activePane
        if let job {
            controller.split(direction, plan: job, make: make)
        } else {
            let title = direction == .right ? "Split Right" : "Split Below"
            try command(title, in: "File").activate {
                controller.terminalWindow?.splitDirection == direction
            }
        }
        try #require(
            controller.activePane !== first && window.firstResponder === controller.terminalView)
    }

    func item(_ title: String, in group: String) throws -> NSMenuItem {
        try root.commandItem(title, in: group)
    }

    func command(_ title: String, in group: String) throws -> PreparedWindow.MenuItem {
        try prepared.menuItem(item(title, in: group), in: root, target: delegate)
    }

    /// A command can become invalid after validation. Exercise its own last line of defense.
    func sendStaleAction(_ item: NSMenuItem) throws {
        try #require(item.target === delegate)
        let action = try #require(item.action)
        try #require(NSApplication.shared.sendAction(action, to: delegate, from: item))
        try prepared.host.checkIsolation()
    }

    func splitByShortcut(_ direction: SplitDirection) throws {
        let previous = controller.activePane
        let right = direction == .right
        let split = try item(right ? "Split Right" : "Split Below", in: "File")
        try prepared.verify(
            .init(right ? "d" : "D", keyCode: 2, modifiers: right ? .command : [.command, .shift]),
            in: root, item: split, target: delegate
        ) {
            controller.activePane !== previous && window.splitDirection == direction
                && window.firstResponder === controller.terminalView
        }
    }

    func focusOtherPane() throws {
        let previous = controller.activePane
        let focus = try item("Focus Other Pane", in: "Window")
        try prepared.verify(
            .init("O", keyCode: 31, modifiers: [.command, .shift]), in: root, item: focus,
            target: delegate
        ) {
            controller.activePane !== previous && window.firstResponder === controller.terminalView
        }
    }

    func openFind() throws {
        let find = try item("Find…", in: "Find")
        try prepared.verify(.init("f", keyCode: 3), in: root, item: find, target: delegate) {
            window.firstResponder is NSTextView && window.firstResponder !== controller.terminalView
        }
    }

    func key(_ key: AppKitHost.Key, in view: NSView) throws {
        try #require(window.firstResponder === view)
        try prepared.host.pressKey(key)
    }

    func type(_ text: String, in view: PrismTerminalView) throws {
        try #require(window.firstResponder === view)
        let elements = try prepared.host.byRole(.textArea, name: "Terminal").all()
        let focused = try elements.filter { try $0.isFocused }
        try #require(focused.count == 1)
        let recipient = try #require(focused.first)
        try #require(try recipient.isFocused)
        try #require(window.firstResponder === view)
        try recipient.typePrintableASCII(text)
    }
}

@MainActor
private struct CommandPasteboards {
    let clipboard = NSPasteboard.withUniqueName()
    let find = NSPasteboard.withUniqueName()

    func factory(_ custom: TerminalSessionFactory?) -> TerminalSessionFactory {
        { frame in
            let session =
                custom?(frame) ?? SwiftTermSession(frame: frame, clipboardPasteboard: clipboard)
            if let view = (session as? SwiftTermSession)?.terminal {
                view.findPasteboard = find
                view.bellStyle = .visual
            }
            if let view = (session as? PrismSession)?.terminal {
                view.findPasteboard = find
                view.clipboard = clipboard
            }
            return session
        }
    }

    func close() {
        find.releaseGlobally()
        clipboard.releaseGlobally()
    }
}

extension NSMenu {
    func choose(_ title: String, at location: SourceLocation = #_sourceLocation) throws {
        let command = try #require(item(withTitle: title), sourceLocation: location)
        performActionForItem(at: index(of: command))
    }

    func commandItem(
        _ title: String, in group: String, sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> NSMenuItem {
        let menu =
            group == "Find"
            ? item(withTitle: "Edit")?.submenu?.item(withTitle: group)?.submenu
            : item(withTitle: group)?.submenu
        return try #require(menu?.item(withTitle: title), sourceLocation: sourceLocation)
    }
}

extension AppFixture {
    func item(_ title: String, in group: String, sourceLocation: SourceLocation = #_sourceLocation)
        throws -> NSMenuItem
    {
        let menu = try #require(application.mainMenu, sourceLocation: sourceLocation)
        return try menu.commandItem(title, in: group, sourceLocation: sourceLocation)
    }

    func dispatch(_ item: NSMenuItem, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let action = try #require(item.action, sourceLocation: sourceLocation)
        try #require(
            application.sendAction(action, to: item.target, from: item),
            sourceLocation: sourceLocation)
    }
}
