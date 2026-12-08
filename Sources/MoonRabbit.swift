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
        let notificationCenter = TerminalNotificationCenter()
        delegate.installNotifications(using: notificationCenter)
        notificationCenter.registerForSystemResponses()
        application.delegate = delegate
        withExtendedLifetime(delegate) {
            application.run()
        }
    }
}

@MainActor
final class TerminalApplicationDelegate: NSObject, NSApplicationDelegate {
    private enum Lifecycle {
        case launching([URL])
        case running, terminating
    }

    private let launchPlan: ShellLaunchPlan
    private let makeSession: TerminalSessionFactory
    private let closeConfirmation: TerminalCloseConfirmation
    private let directoryTitlePolling: TerminalDirectoryTitlePolling
    private let workspace: TerminalWorkspaceRestoration
    private let scrollbackExports = TerminalScrollbackExports()
    private var lifecycle = Lifecycle.launching([])
    private var notifications: TerminalNotifications?
    let buildRevision = readBuildRevision()
    let themePreference: TerminalThemePreference
    var terminalAttention = TerminalAttentionEnvironment()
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
        guard case .launching(let pendingURLs) = lifecycle else { return }
        lifecycle = .running
        let application = NSApplication.shared
        let windowMenu = makeWindowMenu()
        application.mainMenu = makeMenu(windowMenu: windowMenu)
        application.windowsMenu = windowMenu
        if !openTerminalFolders(pendingURLs, from: launchPlan, open: openWindow) {
            workspace.reopen(from: launchPlan, open: openWindow)
        }
        application.activate()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        switch lifecycle {
        case .launching(let pendingURLs): lifecycle = .launching(pendingURLs + urls)
        case .running: openTerminalFolders(urls, from: launchPlan, open: openWindow)
        case .terminating: break
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        notifications?.didBecomeActive()
        (terminalAttention.keyTerminalWindow?.windowController as? TerminalWindowController)?
            .acknowledgeViewedPane()
    }

    func installNotifications(using center: TerminalNotificationCenter) {
        guard notifications == nil else { return }
        notifications = TerminalNotifications(
            center: center, isActive: terminalAttention.isApplicationActive)
        center.openPane = { [weak self] id in
            guard let self, case .running = lifecycle, closeConfirmation.pendingPrompt == nil else {
                return
            }
            openAttentionPane(id)
        }
        center.canPresentTerminalMessage = { [weak self] paneID, token in
            guard let self, case .running = lifecycle else { return false }
            return notifications?.canPresentMessage(in: terminalPane(id: paneID), token: token)
                == true
        }
    }

    @objc func enableDesktopNotifications(_ sender: Any?) {
        notifications?.requestPermission { [weak self] result in
            guard let self, case .running = lifecycle, closeConfirmation.pendingPrompt == nil else {
                return
            }
            showNotificationPermissionResult(result, in: availableSheetWindow)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        requestTermination { approved in sender.reply(toApplicationShouldTerminate: approved) }
    }

    private var availableSheetWindow: NSWindow? {
        if let window = activeController?.window, window.canPresentSheet {
            return window
        }
        return controllers.lazy.compactMap(\.window).first(where: \.canPresentSheet)
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard case .running = lifecycle else { return }
        lifecycle = .terminating
        workspace.save(in: NSApplication.shared, controllers: controllers)
        directoryTitlePolling.stop()
        notifications?.stop()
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

    @objc func splitPane(_ sender: NSMenuItem) {
        guard let direction = sender.representedObject as? SplitDirection else { return }
        activeController?.split(direction, plan: launchPlan, make: makeSession)
    }

}

extension TerminalApplicationDelegate {
    func requestTermination(reply: @escaping TerminalCloseConfirmation.Reply)
        -> NSApplication.TerminateReply
    {
        if let pending = pendingTerminationReply { return pending }
        let count = controllers.reduce(0) { $0 + $1.protectedSessionCount }
        guard count > 0 else {
            return scrollbackExports.deferQuitIfWriting(reply) ? .terminateLater : .terminateNow
        }
        guard let window = availableSheetWindow else { return .terminateCancel }
        let failedWrites = scrollbackExports.failedWriteCount
        closeConfirmation.ask(.quit(count), in: window) { [scrollbackExports] approved in
            let mayQuit = approved && scrollbackExports.failedWriteCount == failedWrites
            if !mayQuit || !scrollbackExports.deferQuitIfWriting(reply) { reply(mayQuit) }
        }
        return .terminateLater
    }

    private var pendingTerminationReply: NSApplication.TerminateReply? {
        if scrollbackExports.isDeferringQuit { return .terminateLater }
        guard let prompt = closeConfirmation.pendingPrompt else { return nil }
        if case .quit = prompt { return .terminateLater }
        return .terminateCancel
    }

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
            isUnoccluded: directoryTitlePolling.isUnoccluded,
            notify: { [weak self] pane, event in self?.notifications?.receive(event, from: pane) })
        (controller.window as? TerminalWindow)?.scrollbackExports = scrollbackExports
        controller.terminalAttention = terminalAttention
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

    private func makeEditMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(
            withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let clear = #selector(SystemAppearanceTerminalView.clearTerminalScrollback(_:))
        edit.addItem(withTitle: "Clear Scrollback", action: clear, keyEquivalent: "k")
        edit.addItem(withTitle: "Find", action: nil, keyEquivalent: "").submenu = makeFindMenu()
        return edit
    }
}
