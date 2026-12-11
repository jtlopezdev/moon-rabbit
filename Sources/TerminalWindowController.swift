// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

typealias TerminalSessionFactory = @MainActor (NSRect) -> any TerminalSession

@MainActor
final class TerminalWindowController: NSWindowController, NSWindowDelegate {
    private var panes: [TerminalPane]
    private(set) var activePane: TerminalPane
    private let closeConfirmation: TerminalCloseConfirmation
    private let notify: ((TerminalPane, TerminalPaneNotification) -> Void)?
    var onClose: ((TerminalWindowController) -> Void)?
    var onChildTermination: ((@escaping TerminalChildReaped) -> Void)?
    var onKeyboardFocusChanged: ((TerminalWindow?) -> Void)?
    var terminalAttention = TerminalAttentionEnvironment()
    let homeDirectory = FileManager.default.homeDirectoryForCurrentUser.path
    let isUnoccluded: @MainActor (NSWindow) -> Bool

    var terminalView: NSView { activePane.view }
    var paneViews: [NSView] { panes.map(\.view) }
    var terminalPanes: [TerminalPane] { panes }
    var needsInput: Bool { panes.contains(where: \.needsInput) }
    var terminalWindow: TerminalWindow? { window as? TerminalWindow }
    private var paneActionWindow: NSWindow? {
        closeConfirmation.pendingPrompt == nil && window?.attachedSheet == nil ? window : nil
    }
    var canPerformPaneCommands: Bool { paneActionWindow != nil && !activePane.session.isClosed }
    var focusedCommandSession: (any TerminalSession)? {
        guard canPerformPaneCommands, window?.firstResponder === terminalView else { return nil }
        return activePane.session
    }
    var canCloseFocusedPane: Bool { paneActionWindow != nil }
    var canSplit: Bool { panes.count == 1 && canPerformPaneCommands }
    var canFocusOtherPane: Bool { panes.count > 1 && paneActionWindow != nil }

    init(
        session: any TerminalSession,
        theme: TerminalTheme = .moonRabbit,
        closeConfirmation: TerminalCloseConfirmation = TerminalCloseConfirmation(),
        isUnoccluded: @escaping @MainActor (NSWindow) -> Bool = {
            $0.occlusionState.contains(.visible)
        },
        notify: ((TerminalPane, TerminalPaneNotification) -> Void)? = nil
    ) {
        self.isUnoccluded = isUnoccluded
        self.notify = notify
        let pane = TerminalPane(session: session, notify: notify)
        panes = [pane]
        activePane = pane
        self.closeConfirmation = closeConfirmation
        let window = TerminalWindow(
            contentRect: TerminalWindow.defaultContentRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        super.init(window: window)
        window.install(terminalView)
        window.applyTheme(theme)
        observeFocus(in: window)
        installAppearance(for: pane, theme: window.theme)
        applyActivePanePresentation()
        window.minSize = NSSize(width: 260, height: 150)
        window.delegate = self
        window.onReveal = { [weak self] in self?.refreshVisibleTabGroupDirectoryTitles() }
        window.center()
    }

    private func observeFocus(in window: TerminalWindow) {
        window.onFirstResponderChanged = { [weak self] responder in
            guard let self else { return }
            if let view = responder as? NSView { responderFocused(view) }
            onKeyboardFocusChanged?(nil)
        }
        window.onTabSelected = { [weak self] in
            self?.onKeyboardFocusChanged?(nil)
            self?.acknowledgeViewedPane()
        }
    }

    required init?(coder: NSCoder) { nil }

    func open(
        _ plan: ShellLaunchPlan,
        restoring split: (
            configuration: TerminalWorkspacePlan.Split, makeSession: TerminalSessionFactory
        )? = nil
    ) {
        let primary = activePane
        guard primary.session.canLaunch, let window = terminalWindow else { return }
        primary.prepare(plan)
        let secondary = split.map { configuration, make in
            installSplitPane(
                configuration.direction, plan: configuration.launchPlan, in: window, make: make)
        }
        showWindow(nil)
        for case let tab as TerminalWindow in window.tabGroup?.windows ?? [window] {
            tab.watchTabSelection()
        }
        let focused = split?.configuration.selectsSecondary == true ? secondary ?? primary : primary
        layout(focusing: focused, dividerFraction: split?.configuration.dividerFraction)
        primary.session.launch(plan)
        if let secondary, let split { secondary.session.launch(split.configuration.launchPlan) }
    }

    func findInTerminal(_ sender: NSMenuItem) {
        guard canPerformPaneCommands else { return }
        activePane.session.find(sender)
    }

    func applyTheme(_ theme: TerminalTheme) {
        guard let window = terminalWindow, window.theme != theme else { return }
        window.applyTheme(theme)
        for pane in panes { pane.session.applyTheme(theme) }
        updateBackground(for: activePane)
    }

    func zoomText(_ zoom: TerminalTextZoom) {
        guard canPerformPaneCommands else { return }
        activePane.session.zoomText(zoom)
    }

    func performHistoryAction(_ action: TerminalHistoryAction) {
        guard canPerformPaneCommands else { return }
        activePane.session.performHistoryAction(action)
    }

    func windowWillClose(_ notification: Notification) {
        onKeyboardFocusChanged?(terminalWindow)
        closeSession()
        onClose?(self)
    }

    func closeSession() {
        terminalWindow?.stopWatchingTabSelection()
        for pane in panes { close(pane) }
        terminalWindow?.setTabBadge(nil)
    }

    private func close(_ pane: TerminalPane) {
        if let child = pane.close() { onChildTermination?(child) }
    }
}

extension TerminalWindowController {
    func directoryForNewShell() -> String? {
        activePane.sampleShellDirectory().flatMap { isUsableLocalDirectory($0) ? $0 : nil }
    }

    func split(_ direction: SplitDirection, plan: ShellLaunchPlan, make: TerminalSessionFactory) {
        guard canSplit, let window = terminalWindow else { return }
        let plan = plan.startingIn(directoryForNewShell())
        let pane = installSplitPane(direction, plan: plan, in: window, make: make)
        layout(focusing: pane)
        pane.session.launch(plan)
    }

    private func installSplitPane(
        _ direction: SplitDirection, plan: ShellLaunchPlan, in window: TerminalWindow,
        make: TerminalSessionFactory
    ) -> TerminalPane {
        let pane = TerminalPane(session: make(activePane.view.frame), notify: notify)
        pane.prepare(plan)
        panes.append(pane)
        window.attachSplitPane(pane.view, direction: direction)
        installAppearance(for: pane, theme: window.theme)
        return pane
    }

    func focusOtherPane() {
        if canFocusOtherPane, let other = panes.first(where: { $0 !== activePane }) {
            window?.makeFirstResponder(other.view)
        }
    }

    private func responderFocused(_ view: NSView) {
        guard let pane = panes.first(where: { view === $0.view || view.isDescendant(of: $0.view) }),
            pane !== activePane
        else { return }
        activePane = pane
        applyActivePanePresentation()
    }

    private func layout(focusing pane: TerminalPane, dividerFraction: Double? = nil) {
        window?.makeFirstResponder(pane.view)
        let minimumSizes = dividerFraction == nil ? [] : panes.map(\.session.minimumViewportSize)
        terminalWindow?.layoutTerminalPanes(
            dividerFraction: dividerFraction, minimumViewportSizes: minimumSizes)
        applyActivePanePresentation()
    }

    private func installAppearance(for pane: TerminalPane, theme: TerminalTheme) {
        pane.session.onEvent = { [weak self, weak pane] event in
            if let pane { self?.receive(event, from: pane) }
        }
        pane.session.isActivePane = { [weak self, weak pane] in
            guard let pane else { return false }
            return self?.activePane === pane
        }
        pane.session.installAppearance(theme: theme)
    }

    private func receive(_ event: TerminalSessionEvent, from pane: TerminalPane) {
        pane.receive(event)
        if case .bell = event, !receiveBell(from: pane) { return }
        updatePresentation(for: event, from: pane)
    }

}

extension TerminalWindowController {
    var requiresCloseConfirmation: Bool { panes.contains(where: \.requiresCloseConfirmation) }

    func closeFocusedPane() {
        guard let window = paneActionWindow else { return }
        guard panes.count == 2 else { return window.performClose(nil) }
        let pane = activePane
        guard pane.requiresCloseConfirmation else { return removePane(pane) }
        closeConfirmation.ask(.closePane, in: window) { [weak self, weak pane] approved in
            guard approved, let pane else { return }
            self?.removePane(pane)
        }
    }

    private func removePane(_ target: TerminalPane) {
        guard let window = terminalWindow, panes.contains(where: { $0 === target }),
            let survivor = panes.first(where: { $0 !== target }), !survivor.session.isClosed
        else { return }
        panes = [survivor]
        activePane = survivor
        close(target)
        window.removeSplitPane(target.view)
        window.contentView?.layoutSubtreeIfNeeded()
        window.makeFirstResponder(survivor.view)
        updateTabBadge()
        applyActivePanePresentation()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard closeConfirmation.pendingPrompt == nil else { return false }
        guard requiresCloseConfirmation else { return true }
        let prompt: TerminalClosePrompt = panes.count == 1 ? .close : .closeTab
        closeConfirmation.ask(prompt, in: sender.tabGroup?.selectedWindow ?? sender) {
            [weak self, weak sender] approved in
            guard approved, let self, let sender, !self.activePane.session.isClosed else { return }
            sender.close()
        }
        return false
    }
}
