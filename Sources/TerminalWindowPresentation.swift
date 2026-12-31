// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalWindowController {
    func applyTheme(_ theme: TerminalTheme) {
        guard !activePane.session.isClosed, let window = terminalWindow, window.theme != theme
        else { return }
        window.applyTheme(theme)
        for pane in terminalPanes { pane.session.applyTheme(theme) }
        updateBackground(for: activePane)
    }

    func receive(_ event: TerminalSessionEvent, from pane: TerminalPane) {
        pane.receive(event) { update in
            // Apply the badge before notifying the picker so a nested update wins.
            updateTabBadge(using: update)
            return attentionPresentation(for: pane)
        }
        draftPairing?.checkExit(of: pane)
        switch event {
        case .bell:
            receiveBell(from: pane)
        case .launchFailed:
            updateTabBadge()
            updateTitle(for: pane)
        case .titleChanged, .programStatusesChanged, .exited:
            updateTitle(for: pane, after: event)
        case .directoryReported:
            receiveDirectoryReport(from: pane)
        case .backgroundChanged:
            updateBackground(for: pane)
        }
    }

    func attentionPresentation(for pane: TerminalPane) -> TerminalAttentionPresentation {
        guard let window = terminalWindow else { return .detached }
        return TerminalAttentionPresentation(
            customTitle: window.customTabTitle,
            splitPosition: window.splitDirection?.panePositionLabel(
                isPrimary: terminalPanes.first === pane))
    }

    func updateTabBadge(using update: TerminalPaneAttention? = nil) {
        guard let window = terminalWindow else { return }
        let badge = terminalTabBadge(
            panes: terminalPanes.map { $0.tabIndicator(using: update) },
            split: window.splitDirection,
            hasUnreadBell: terminalPanes.contains(where: \.hasUnreadBell))
        window.setTabBadge(badge)
    }

    private func receiveBell(from pane: TerminalPane) {
        guard !pane.session.isClosed else { return }
        terminalWindow?.watchTabSelection()
        let action = TerminalBellAction.receive(
            in: exposure(of: pane), alreadyUnread: pane.hasUnreadBell)
        guard action != .ignore else { return }
        pane.recordUnreadBell()
        if action == .markUnreadAndBounce { terminalAttention.requestDockAttention() }
        updateTabBadge()
    }

    func exposure(of pane: TerminalPane) -> TerminalPaneExposure {
        terminalAttention.exposure(in: terminalWindow, paneIsActive: pane === activePane)
    }

    func acknowledgeViewedPane() {
        guard exposure(of: activePane) == .viewed, activePane.markViewed() else { return }
        updateTabBadge()
    }

    func windowDidChangeOcclusionState(_: Notification) { refreshVisibleTabGroupDirectoryTitles() }

    func windowDidBecomeKey(_: Notification) {
        updateTerminalFocus(isKey: true)
        appDelegate?.keyboardFocusChanged()
        refreshVisibleTabGroupDirectoryTitles()
        acknowledgeViewedPane()
    }

    func windowDidResignKey(_: Notification) {
        updateTerminalFocus(isKey: false)
        terminalWindow?.sharingSidebar?.panel?.interruptReview()
        appDelegate?.keyboardFocusChanged(excluding: terminalWindow)
    }

    func windowWillBeginSheet(_: Notification) {
        updateTerminalFocus(isKey: false)
        terminalWindow?.sharingSidebar?.panel?.interruptReview()
        appDelegate?.keyboardFocusChanged(excluding: terminalWindow)
    }

    func windowDidEndSheet(_: Notification) {
        updateTerminalFocus()
        appDelegate?.keyboardFocusChanged()
    }

    func updateTerminalFocus(isKey: Bool? = nil) {
        let focused = (isKey ?? (window?.isKeyWindow == true)) && hasTerminalKeyboardFocus
        for pane in terminalPanes {
            pane.session.setKeyboardFocus(focused && pane.view === window?.firstResponder)
        }
    }

    var hasTerminalKeyboardFocus: Bool {
        guard let window = terminalWindow, window.attachedSheet == nil,
            (window.tabGroup?.selectedWindow ?? window) === window
        else { return false }
        return terminalPanes.contains { !$0.session.isClosed && $0.view === window.firstResponder }
    }

    func windowDidBecomeMain(_: Notification) {
        if window?.isKeyWindow == false { refreshVisibleTabGroupDirectoryTitles() }
    }

    func refreshVisibleTabGroupDirectoryTitles() {
        terminalWindow?.watchTabSelection()
        refreshVisibleDirectoryTitle()
        for tab in window?.tabGroup?.windows ?? [] where tab !== window {
            (tab.windowController as? TerminalWindowController)?.refreshVisibleDirectoryTitle()
        }
    }

    func refreshVisibleDirectoryTitle() {
        let pane = activePane
        guard canPublishDirectoryTitle(for: pane), pane.sampleShellDirectory() != nil else {
            return
        }
        updateTitle(for: pane)
    }

    private func receiveDirectoryReport(from pane: TerminalPane) {
        // A report prompts a local sample even for a pane that is out of view.
        guard pane.sampleShellDirectory() != nil, canPublishDirectoryTitle(for: pane) else {
            return
        }
        updateTitle(for: pane)
    }

    private func canPublishDirectoryTitle(for pane: TerminalPane) -> Bool {
        pane === activePane
            && terminalWindow?.canRefreshDirectoryTitle(isUnoccluded: isUnoccluded) == true
    }

    func updateTitle(for pane: TerminalPane, after event: TerminalSessionEvent? = nil) {
        guard pane === activePane else { return }
        if case .titleChanged = event {
            scheduleTitleUpdate()
        } else {
            terminalWindow?.setTerminalTitle(pane.tabTitle(homeDirectory: homeDirectory))
        }
    }

    // Pane state and attention change on every event. Only native chrome
    // can wait. A focus change or exit may have superseded the original title.
    private func scheduleTitleUpdate() {
        guard !titleUpdateScheduled else { return }
        titleUpdateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            titleUpdateScheduled = false
            guard !activePane.session.isClosed else { return }
            updateTitle(for: activePane)
        }
    }

    func updateBackground(for pane: TerminalPane) {
        guard pane === activePane, let window else { return }
        let color = pane.session.backgroundColor
        if window.backgroundColor != color { window.backgroundColor = color }
    }

    func applyActivePanePresentation() {
        terminalWindow?.setFocusedPane(activePane.view)
        if canPublishDirectoryTitle(for: activePane) { activePane.sampleShellDirectory() }
        updateTitle(for: activePane)
        updateBackground(for: activePane)
        acknowledgeViewedPane()
    }
}
