// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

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
        let delegate = TerminalApplicationDelegate(launchPlan: startupLaunchPlan()) {
            SwiftTermSession(frame: $0)
        }
        delegate.updater = TerminalUpdater(
            feedURL: Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String)
        let notificationCenter = TerminalNotificationCenter()
        delegate.installNotifications(using: notificationCenter)
        delegate.installSecureKeyboard(using: TerminalSecureKeyboard.applySystem)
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
        case closingChildren(TerminalWorkspaceSnapshot?)
        case running, terminating
    }

    private let launchPlan: ShellLaunchPlan
    private let makeSession: TerminalSessionFactory
    private let closeConfirmation: TerminalCloseConfirmation
    private let directoryTitlePolling: TerminalDirectoryTitlePolling
    private let workspace: TerminalWorkspaceRestoration
    private let termination: TerminalApplicationTermination
    private var lifecycle = Lifecycle.launching([])
    private var notifications: TerminalNotifications?
    var updater: TerminalUpdater?
    private(set) var secureKeyboard: TerminalSecureKeyboard?
    let buildRevision = readBuildRevision()
    let themePreference: TerminalThemePreference
    let fontMenu: TerminalFontMenu
    var terminalAttention = TerminalAttentionEnvironment()
    var windowSelection = { TerminalWindowSelection.read(in: .shared) }
    private(set) var controllers: [TerminalWindowController] = []
    var pendingClosePrompt: TerminalClosePrompt? { closeConfirmation.pendingPrompt }
    init(
        launchPlan: ShellLaunchPlan,
        closeConfirmation: TerminalCloseConfirmation = TerminalCloseConfirmation(),
        defaults: UserDefaults = .standard,
        directoryTitlePolling: TerminalDirectoryTitlePolling = TerminalDirectoryTitlePolling(),
        makeSession: @escaping TerminalSessionFactory
    ) {
        self.launchPlan = launchPlan
        let fontPreference = TerminalFontPreference(defaults: defaults)
        fontMenu = TerminalFontMenu(preference: fontPreference)
        self.makeSession = { frame in
            let session = makeSession(frame)
            session.applyFont(fontPreference.selected.font)
            return session
        }
        self.closeConfirmation = closeConfirmation
        termination = TerminalApplicationTermination(confirmation: closeConfirmation)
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
            workspace.reopen(from: launchPlan, open: openTerminalTab)
        }
        application.activate()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        switch lifecycle {
        case .launching(let pendingURLs): lifecycle = .launching(pendingURLs + urls)
        case .running: openTerminalFolders(urls, from: launchPlan, open: openWindow)
        case .closingChildren, .terminating: break
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        secureKeyboard?.refresh()
        notifications?.didBecomeActive()
        (terminalAttention.keyTerminalWindow?.windowController as? TerminalWindowController)?
            .acknowledgeViewedPane()
    }

    func applicationDidResignActive(_ notification: Notification) {
        secureKeyboard?.suspend()
    }

    func installSecureKeyboard(using driver: @escaping SecureKeyboardDriver) {
        guard secureKeyboard == nil else { return }
        secureKeyboard = TerminalSecureKeyboard(apply: driver) { [weak self] excluded in
            guard let self, case .running = lifecycle else { return false }
            return hasTerminalKeyboardFocus(excluding: excluded)
        }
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

    func applicationWillTerminate(_ notification: Notification) {
        let snapshot: TerminalWorkspaceSnapshot?
        switch lifecycle {
        case .running:
            snapshot = workspace.snapshot(in: NSApplication.shared, controllers: controllers)
        case .closingChildren(let captured): snapshot = captured
        case .launching, .terminating: return
        }
        lifecycle = .terminating
        secureKeyboard?.stop()
        workspace.save(snapshot)
        directoryTitlePolling.stop()
        notifications?.stop()
        for controller in controllers { controller.closeSession() }
    }

    private func beginClosingChildren() {
        guard case .running = lifecycle else { return }
        let snapshot = workspace.snapshot(in: NSApplication.shared, controllers: controllers)
        lifecycle = .closingChildren(snapshot)
        secureKeyboard?.suspend()
        for controller in controllers { controller.closeSession() }
    }

    private func resumeAfterIncompleteQuit() {
        guard case .closingChildren = lifecycle else { return }
        lifecycle = .running
        secureKeyboard?.refresh()
    }

    @objc func newWindow(_ sender: Any?) {
        guard case .running = lifecycle else { return }
        openWindow(tabOf: nil, plan: launchPlan)
    }

    @objc func newWindowForTab(_ sender: Any?) {
        guard case .running = lifecycle else { return }
        let source = activeController
        openWindow(tabOf: source, plan: launchPlan.startingIn(source?.directoryForNewShell()))
    }

    @objc func splitPane(_ sender: NSMenuItem) {
        guard case .running = lifecycle, let direction = sender.representedObject as? SplitDirection
        else { return }
        activeController?.split(direction, plan: launchPlan, make: makeSession)
    }
}

extension TerminalApplicationDelegate {
    func requestTermination(reply: @escaping TerminalCloseConfirmation.Reply)
        -> NSApplication.TerminateReply
    {
        termination.request(
            protectedSessions: { [weak self] in protectedQuitPaneIDs(in: self?.controllers ?? []) },
            in: { [weak self] in self?.availableSheetWindow },
            prepare: { [weak self] in self?.beginClosingChildren() },
            reply: { [weak self] approved in
                if !approved { self?.resumeAfterIncompleteQuit() }
                reply(approved)
            })
    }

    @discardableResult
    private func openWindow(
        tabOf source: TerminalWindowController?, plan: ShellLaunchPlan
    ) -> TerminalWindowController {
        openTerminalTab(
            tabOf: source,
            startup: TerminalWorkspacePlan.Tab(launchPlan: plan, customTitle: nil, split: nil))
    }

    private func openTerminalTab(
        tabOf source: TerminalWindowController?, startup: TerminalWorkspacePlan.Tab
    ) -> TerminalWindowController {
        let session = makeSession(TerminalWindow.defaultContentRect)
        let controller = TerminalWindowController(
            session: session, theme: themePreference.selected, closeConfirmation: closeConfirmation,
            isUnoccluded: directoryTitlePolling.isUnoccluded,
            notify: { [weak self] pane, event in self?.notifications?.receive(event, from: pane) })
        (controller.window as? TerminalWindow)?.scrollbackExports = termination.exports
        controller.terminalAttention = terminalAttention
        controller.onKeyboardFocusChanged = { [weak self] excluded in
            self?.secureKeyboard?.refresh(excluding: excluded)
        }
        controller.onClose = { [weak self] closed in
            self?.removeController(closed)
        }
        controller.onChildTermination = { [weak termination] in termination?.track($0) }
        controllers.append(controller)
        if let source, let window = controller.window {
            source.window?.addTabbedWindow(window, ordered: .above)
        }
        controller.open(startup.launchPlan, restoring: startup.split.map { ($0, makeSession) })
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
