// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
final class TerminalWindowController: NSWindowController, NSWindowDelegate {
    private var panes: [TerminalPane]
    private var activePane: TerminalPane
    private let closeConfirmation: TerminalCloseConfirmation
    private let attentionChanged: ((TerminalPane) -> Void)?
    var onClose: ((TerminalWindowController) -> Void)?
    private let homeDirectory = FileManager.default.homeDirectoryForCurrentUser.path
    private let isUnoccluded: @MainActor (NSWindow) -> Bool

    var terminalView: NSView { activePane.view }
    var paneViews: [NSView] { panes.map(\.view) }
    var shellDirectory: String? { activePane.session.shellDirectory() }
    var directoryForNewShell: String? {
        shellDirectory.flatMap { isUsableLocalDirectory($0) ? $0 : nil }
    }
    var terminalPanes: [TerminalPane] { panes }
    var needsInput: Bool { panes.contains(where: \.needsInput) }
    private var terminalWindow: TerminalWindow? { window as? TerminalWindow }
    private var paneActionWindow: NSWindow? {
        closeConfirmation.pendingPrompt == nil && window?.attachedSheet == nil ? window : nil
    }
    var canSplit: Bool {
        panes.count == 1 && !activePane.session.isClosed && paneActionWindow != nil
    }
    var canFocusOtherPane: Bool { panes.count > 1 && paneActionWindow != nil }

    init(
        session: any TerminalSession,
        theme: TerminalTheme = .moonRabbit,
        closeConfirmation: TerminalCloseConfirmation = TerminalCloseConfirmation(),
        isUnoccluded: @escaping @MainActor (NSWindow) -> Bool = {
            $0.occlusionState.contains(.visible)
        },
        attentionChanged: ((TerminalPane) -> Void)? = nil
    ) {
        self.isUnoccluded = isUnoccluded
        self.attentionChanged = attentionChanged
        let pane = TerminalPane(session: session, attentionChanged: attentionChanged)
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
        window.onResponderFocused = { [weak self] view in self?.responderFocused(view) }
        installAppearance(for: pane, theme: window.theme)
        applyActivePanePresentation()
        window.minSize = NSSize(width: 260, height: 150)
        window.delegate = self
        window.onReveal = { [weak self] in self?.refreshVisibleTabGroupDirectoryTitles() }
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    func open(_ plan: ShellLaunchPlan) {
        let pane = activePane
        guard pane.session.canLaunch else { return }
        pane.prepare(plan)
        showWindow(nil)
        layoutAndLaunch(pane, plan: plan)
    }

    func findInTerminal(_ sender: NSMenuItem) { activePane.session.find(sender) }

    func applyTheme(_ theme: TerminalTheme) {
        guard let window = terminalWindow, window.theme != theme else { return }
        window.applyTheme(theme)
        for pane in panes { pane.session.applyTheme(theme) }
        updateBackground(for: activePane)
    }

    func zoomText(_ zoom: TerminalTextZoom) { activePane.session.zoomText(zoom) }

    func performHistoryAction(_ action: TerminalHistoryAction) {
        activePane.session.performHistoryAction(action)
    }

    func windowWillClose(_ notification: Notification) {
        closeSession()
        onClose?(self)
    }

    func closeSession() {
        for pane in panes { pane.close() }
        terminalWindow?.setTabIndicator(nil)
    }
}

extension TerminalWindowController {
    func split(_ direction: SplitDirection, plan: ShellLaunchPlan, make: TerminalSessionFactory) {
        guard canSplit, let window = terminalWindow else { return }
        let plan = plan.startingIn(directoryForNewShell)
        let pane = TerminalPane(
            session: make(activePane.view.frame), attentionChanged: attentionChanged)
        pane.prepare(plan)
        panes.append(pane)
        window.addSplitPane(pane.view, direction: direction)
        installAppearance(for: pane, theme: window.theme)
        layoutAndLaunch(pane, plan: plan)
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

    private func layoutAndLaunch(_ pane: TerminalPane, plan: ShellLaunchPlan) {
        window?.makeFirstResponder(pane.view)
        window?.contentView?.layoutSubtreeIfNeeded()
        applyActivePanePresentation()
        pane.session.launch(plan)
    }

    private func installAppearance(for pane: TerminalPane, theme: TerminalTheme) {
        pane.session.onEvent = { [weak self, weak pane] event in
            if let pane { self?.receive(event, from: pane) }
        }
        pane.session.installAppearance(theme: theme)
    }

    private func receive(_ event: TerminalSessionEvent, from pane: TerminalPane) {
        pane.receive(event)
        switch event {
        case .programStatusesChanged:
            updateTabIndicator()
        case .exited, .launchFailed:
            updateTabIndicator()
            updateTitle(for: pane)
        case .titleChanged:
            updateTitle(for: pane)
        case .directoryReported:
            refreshVisibleDirectoryTitle(from: pane)
        case .backgroundChanged:
            updateBackground(for: pane)
        }
    }

    private var tabIndicator: TerminalTabIndicator? {
        let indicators = panes.compactMap(\.tabIndicator)
        return terminalTabIndicator(
            needsInput: indicators.contains(.needsInput),
            hasReadyResult: indicators.contains(.resultReady))
    }

    private func updateTabIndicator() { terminalWindow?.setTabIndicator(tabIndicator) }
}

extension TerminalWindowController {
    var protectedSessionCount: Int { panes.count(where: \.requiresCloseConfirmation) }
    var requiresCloseConfirmation: Bool { protectedSessionCount > 0 }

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
        target.close()
        window.removeSplitPane(target.view)
        window.contentView?.layoutSubtreeIfNeeded()
        window.makeFirstResponder(survivor.view)
        updateTabIndicator()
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

extension TerminalWindowController {
    func windowDidChangeOcclusionState(_: Notification) { refreshVisibleTabGroupDirectoryTitles() }

    func windowDidBecomeKey(_: Notification) { refreshVisibleTabGroupDirectoryTitles() }

    func windowDidBecomeMain(_: Notification) {
        if window?.isKeyWindow == false { refreshVisibleTabGroupDirectoryTitles() }
    }

    private func refreshVisibleTabGroupDirectoryTitles() {
        refreshVisibleDirectoryTitle()
        for tab in window?.tabGroup?.windows ?? [] where tab !== window {
            (tab.windowController as? TerminalWindowController)?.refreshVisibleDirectoryTitle()
        }
    }

    func refreshVisibleDirectoryTitle(from source: TerminalPane? = nil) {
        guard source == nil || source === activePane,
            terminalWindow?.canRefreshDirectoryTitle(isUnoccluded: isUnoccluded) == true
        else { return }
        if activePane.refreshDirectory() { updateTitle(for: activePane) }
    }

    private func updateTitle(for pane: TerminalPane) {
        guard pane === activePane else { return }
        let title = pane.tabTitle(homeDirectory: homeDirectory)
        terminalWindow?.setTerminalTitle(title.label, toolTip: title.toolTip)
    }

    private func updateBackground(for pane: TerminalPane) {
        guard pane === activePane, let window else { return }
        let color = pane.session.backgroundColor
        if window.backgroundColor != color { window.backgroundColor = color }
    }

    private func applyActivePanePresentation() {
        terminalWindow?.setFocusedPane(activePane.view)
        updateTitle(for: activePane)
        updateBackground(for: activePane)
    }
}
