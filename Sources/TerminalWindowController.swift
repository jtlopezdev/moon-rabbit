import AppKit

@MainActor
final class TerminalWindowController: NSWindowController, NSWindowDelegate {
    private var panes: [TerminalPane]
    private var activePane: TerminalPane
    private let closeConfirmation: TerminalCloseConfirmation
    var onClose: ((TerminalWindowController) -> Void)?
    private let homeDirectory = FileManager.default.homeDirectoryForCurrentUser.path
    private let isUnoccluded: @MainActor (NSWindow) -> Bool
    private let directoryTitlePolling: TerminalDirectoryTitlePolling

    var terminalView: NSView { activePane.view }
    var paneViews: [NSView] { panes.map(\.view) }
    var attentionPanes: [(view: NSView, needsInput: Bool)] {
        panes.map { ($0.view, $0.needsInput) }
    }
    var needsInput: Bool { panes.contains(where: \.needsInput) }
    private var terminalWindow: TerminalWindow? { window as? TerminalWindow }
    var canSplit: Bool {
        panes.count == 1 && !activePane.session.isClosed
            && closeConfirmation.pendingPrompt == nil && window?.attachedSheet == nil
    }

    init(
        session: any TerminalSession,
        theme: TerminalTheme = .moonRabbit,
        closeConfirmation: TerminalCloseConfirmation = TerminalCloseConfirmation(),
        isUnoccluded: @escaping @MainActor (NSWindow) -> Bool = {
            $0.occlusionState.contains(.visible)
        },
        waitForDirectoryPoll: @escaping @MainActor () async throws -> Void = {
            try await Task.sleep(for: .seconds(1), tolerance: .milliseconds(250))
        }
    ) {
        self.isUnoccluded = isUnoccluded
        directoryTitlePolling = TerminalDirectoryTitlePolling(wait: waitForDirectoryPoll)
        let pane = TerminalPane(session: session)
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
        window.onOrderChange = { [weak self] in self?.synchronizeTabGroup() }
        window.center()
    }

    required init?(coder: NSCoder) {
        return nil
    }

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
    }

    func zoomText(_ zoom: TerminalTextZoom) { activePane.session.zoomText(zoom) }

    func performHistoryAction(_ action: TerminalHistoryAction) {
        activePane.session.performHistoryAction(action)
    }

    func inheritedLaunchPlan(from plan: ShellLaunchPlan) -> ShellLaunchPlan {
        plan.startingIn(activePane.usableDirectory)
    }

    func windowWillClose(_ notification: Notification) {
        closeSession()
        onClose?(self)
    }

    func closeSession() {
        for pane in panes {
            pane.close()
        }
        directoryTitlePolling.suspend()
        terminalWindow?.setTabIndicator(nil)
    }
}

extension TerminalWindowController {
    func splitRight(from plan: ShellLaunchPlan, makeSession: TerminalSessionFactory) {
        guard canSplit, let window = terminalWindow else { return }
        let plan = inheritedLaunchPlan(from: plan)
        let left = activePane
        let right = TerminalPane(session: makeSession(left.view.frame))
        right.prepare(plan)
        panes.append(right)
        window.installSplit(left: left.view, right: right.view)
        installAppearance(for: right, theme: window.theme)
        layoutAndLaunch(right, plan: plan)
    }

    func focusOtherPane() {
        guard let window, window.attachedSheet == nil, closeConfirmation.pendingPrompt == nil,
            let other = panes.first(where: { $0 !== activePane })
        else { return }
        window.makeFirstResponder(other.view)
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
        synchronizeDirectoryTitlePolling(refreshImmediately: false)
    }

    private func installAppearance(for pane: TerminalPane, theme: TerminalTheme) {
        pane.session.onEvent = { [weak self, weak pane] event in
            guard let self, let pane else { return }
            pane.receive(event)
            switch event {
            case .programStatusesChanged, .exited, .launchFailed:
                self.terminalWindow?.setTabIndicator(self.tabIndicator)
            case .titleChanged, .backgroundChanged:
                break
            }
            if pane === self.activePane { self.applyActivePanePresentation() }
        }
        pane.session.installAppearance(theme: theme)
    }

    private var tabIndicator: TerminalTabIndicator? {
        let indicators = panes.compactMap(\.tabIndicator)
        return terminalTabIndicator(
            needsInput: indicators.contains(.needsInput),
            hasReadyResult: indicators.contains(.resultReady))
    }
}

extension TerminalWindowController {
    var protectedSessionCount: Int { panes.count(where: \.requiresCloseConfirmation) }
    var requiresCloseConfirmation: Bool { protectedSessionCount > 0 }

    func closeFocusedPane() {
        guard let window, window.attachedSheet == nil, closeConfirmation.pendingPrompt == nil else {
            return
        }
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
        window.removeSplit(keeping: survivor.view)
        window.contentView?.layoutSubtreeIfNeeded()
        window.makeFirstResponder(survivor.view)
        window.setTabIndicator(tabIndicator)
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
    func windowDidChangeOcclusionState(_: Notification) { synchronizeTabGroup() }

    func windowDidBecomeKey(_: Notification) { synchronizeTabGroup() }

    private func synchronizeTabGroup() {
        synchronizeDirectoryTitlePolling()
        for tab in window?.tabGroup?.windows ?? [] where tab !== window {
            (tab.windowController as? TerminalWindowController)?.synchronizeDirectoryTitlePolling()
        }
    }

    private var shouldPollDirectoryTitle: Bool {
        activePane.usesDirectoryTitle && activePane.session.isRunning
            && terminalWindow?.canPollDirectoryTitle(isUnoccluded: isUnoccluded) == true
    }

    private func synchronizeDirectoryTitlePolling(refreshImmediately: Bool = true) {
        guard shouldPollDirectoryTitle else { return directoryTitlePolling.suspend() }
        let started = directoryTitlePolling.start { [weak self] in
            self?.refreshVisibleDirectoryTitle() == true
        }
        if started && refreshImmediately { _ = refreshVisibleDirectoryTitle() }
    }

    private func refreshVisibleDirectoryTitle() -> Bool {
        guard shouldPollDirectoryTitle else { return false }
        activePane.refreshDirectory()
        updateTitle()
        return true
    }

    private func updateTitle() {
        let title = activePane.tabTitle(homeDirectory: homeDirectory)
        terminalWindow?.setTerminalTitle(title.label, toolTip: title.toolTip)
    }

    private func applyActivePanePresentation() {
        terminalWindow?.setFocusedPane(activePane.view)
        updateTitle()
        if let window, let color = activePane.background, window.backgroundColor != color {
            window.backgroundColor = color
        }
        synchronizeDirectoryTitlePolling(refreshImmediately: false)
    }
}
