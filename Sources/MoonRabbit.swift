// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

typealias TerminalSessionFactory = @MainActor (NSRect) -> any TerminalSession

@main
@MainActor
enum MoonRabbit {
    static func main() {
        let application = NSApplication.shared
        NSWindow.allowsAutomaticWindowTabbing = false
        if ProcessInfo.processInfo.environment["MOON_RABBIT_TEST_HOST"] == "1" {
            application.run()
            return
        }
        TerminalThemePreference.migrateLegacySelection(in: .standard, from: "local.moonrabbit.app")
        let delegate = TerminalApplicationDelegate(launchPlan: LoginAccount.launchPlan()) {
            SwiftTermSession(frame: $0)
        }
        application.delegate = delegate
        withExtendedLifetime(delegate) {
            application.run()
        }
    }
}

@MainActor
final class TerminalApplicationDelegate: NSObject, NSApplicationDelegate {
    private enum Lifecycle { case launching, running, terminating }

    private let launchPlan: ShellLaunchPlan
    private let makeSession: TerminalSessionFactory
    private let closeConfirmation: TerminalCloseConfirmation
    private let directoryTitlePolling: TerminalDirectoryTitlePolling
    private let workspace: TerminalWorkspaceRestoration
    private var lifecycle = Lifecycle.launching
    let buildRevision = readBuildRevision()
    let themePreference: TerminalThemePreference
    private(set) var controllers: [TerminalWindowController] = []

    init(
        launchPlan: ShellLaunchPlan,
        closeConfirmation: TerminalCloseConfirmation = TerminalCloseConfirmation(),
        defaults: UserDefaults = .standard,
        directoryTitlePolling: TerminalDirectoryTitlePolling = TerminalDirectoryTitlePolling(),
        makeSession: @escaping TerminalSessionFactory
    ) {
        self.launchPlan = launchPlan
        self.makeSession = makeSession
        self.closeConfirmation = closeConfirmation
        self.directoryTitlePolling = directoryTitlePolling
        workspace = TerminalWorkspaceRestoration(defaults: defaults)
        themePreference = TerminalThemePreference(defaults: defaults)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard lifecycle == .launching else { return }
        lifecycle = .running
        let application = NSApplication.shared
        let windowMenu = makeWindowMenu()
        application.mainMenu = makeMenu(windowMenu: windowMenu)
        application.windowsMenu = windowMenu
        workspace.reopen(from: launchPlan, open: openWindow)
        application.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        requestTermination { approved in sender.reply(toApplicationShouldTerminate: approved) }
    }

    func requestTermination(reply: @escaping TerminalCloseConfirmation.Reply)
        -> NSApplication.TerminateReply
    {
        if let prompt = closeConfirmation.pendingPrompt {
            if case .quit = prompt { return .terminateLater }
            return .terminateCancel
        }
        let count = controllers.reduce(0) { $0 + $1.protectedSessionCount }
        guard count > 0 else { return .terminateNow }
        guard let window = terminationSheetWindow else { return .terminateCancel }
        closeConfirmation.ask(.quit(count), in: window, reply: reply)
        return .terminateLater
    }

    private var terminationSheetWindow: NSWindow? {
        if let window = activeController?.window, window.canPresentCloseConfirmation {
            return window
        }
        return controllers.lazy.compactMap(\.window).first(where: \.canPresentCloseConfirmation)
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard lifecycle == .running else { return }
        lifecycle = .terminating
        workspace.save(in: NSApplication.shared, controllers: controllers)
        directoryTitlePolling.stop()
        for controller in controllers {
            controller.closeSession()
        }
    }

    @objc func newWindow(_ sender: Any?) {
        openWindow(tabOf: nil, plan: launchPlan)
    }

    @objc func newWindowForTab(_ sender: Any?) {
        let source = activeController
        openWindow(tabOf: source, plan: launchPlan.startingIn(source?.directoryForNewShell))
    }

    @objc private func splitRight(_ sender: Any?) {
        activeController?.splitRight(from: launchPlan, makeSession: makeSession)
    }

    @objc private func closeFocusedPane(_ sender: Any?) {
        activeController?.closeFocusedPane()
    }
}

extension TerminalApplicationDelegate {
    var activeController: TerminalWindowController? {
        let application = NSApplication.shared
        let window =
            application.keyWindow ?? application.mainWindow ?? application.orderedWindows.first
        return window?.windowController as? TerminalWindowController
    }

    @discardableResult
    private func openWindow(
        tabOf source: TerminalWindowController?, plan: ShellLaunchPlan
    ) -> TerminalWindowController {
        let session = makeSession(TerminalWindow.defaultContentRect)
        let controller = TerminalWindowController(
            session: session, theme: themePreference.selected, closeConfirmation: closeConfirmation,
            isUnoccluded: directoryTitlePolling.isUnoccluded)
        controller.onClose = { [weak self] closed in
            self?.removeController(closed)
        }
        controllers.append(controller)
        if let source, let window = controller.window {
            source.window?.addTabbedWindow(window, ordered: .above)
        }
        controller.open(plan)
        directoryTitlePolling.start { [weak self] in
            guard let self else { return }
            for controller in controllers { controller.refreshVisibleDirectoryTitle() }
        }
        return controller
    }

    private func removeController(_ controller: TerminalWindowController) {
        controllers.removeAll { $0 === controller }
        if controllers.isEmpty { directoryTitlePolling.stop() }
    }
}

extension TerminalApplicationDelegate {
    private func makeMenu(windowMenu: NSMenu) -> NSMenu {
        let menu = NSMenu()
        let application = makeApplicationMenu()

        for submenu in [application, makeFileMenu(), makeEditMenu(), makeViewMenu(), windowMenu] {
            let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
            item.submenu = submenu
            menu.addItem(item)
        }
        return menu
    }

    private func makeFileMenu() -> NSMenu {
        let file = NSMenu(title: "File")
        file.addItem(
            withTitle: "New Window", action: #selector(newWindow(_:)), keyEquivalent: "n"
        ).target = self
        file.addItem(
            withTitle: "New Tab", action: #selector(newWindowForTab(_:)), keyEquivalent: "t"
        ).target = self
        file.addItem(
            withTitle: "Split Right", action: #selector(splitRight(_:)), keyEquivalent: "d"
        ).target = self
        file.addItem(
            withTitle: "Close", action: #selector(closeFocusedPane(_:)), keyEquivalent: "w"
        ).target = self
        return file
    }

    private func makeEditMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(
            withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let find = NSMenu(title: "Find")
        addFindItem("Find…", action: .showFindPanel, key: "f", to: find)
        addFindItem("Find Next", action: .next, key: "g", to: find)
        addFindItem("Find Previous", action: .previous, key: "G", to: find)
        edit.addItem(withTitle: "Find", action: nil, keyEquivalent: "").submenu = find
        return edit
    }

    private func addFindItem(
        _ title: String, action: NSFindPanelAction, key: String, to menu: NSMenu
    ) {
        let item = menu.addItem(
            withTitle: title, action: #selector(findInTerminal(_:)), keyEquivalent: key)
        item.target = self
        item.tag = Int(action.rawValue)
    }
}

extension TerminalApplicationDelegate {
    @objc func jumpToNextNeedsInput(_ sender: Any?) {
        let panes = controllersInTabOrder.flatMap {
            controller -> [(view: NSView, needsInput: Bool, window: NSWindow)] in
            guard let window = controller.window else { return [] }
            let acceptsFocus = window.attachedSheet == nil
            return controller.attentionPanes.map {
                (view: $0.view, needsInput: $0.needsInput && acceptsFocus, window: window)
            }
        }
        let activeView = activeController?.terminalView
        let current = panes.firstIndex { $0.view === activeView }
        guard let index = ProgramAttention.nextTab(after: current, in: panes.map(\.needsInput))
        else {
            return
        }
        let window = panes[index].window
        window.tabGroup?.selectedWindow = window
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(panes[index].view)
    }

    private var controllersInTabOrder: [TerminalWindowController] {
        // Keep window groups in creation order so changing focus doesn't reorder the cycle.
        var seenGroups = Set<ObjectIdentifier>()
        return controllers.flatMap { controller -> [TerminalWindowController] in
            guard let group = controller.window?.tabGroup else { return [controller] }
            guard seenGroups.insert(ObjectIdentifier(group)).inserted else { return [] }
            return group.windows.compactMap { $0.windowController as? TerminalWindowController }
        }
    }
}
