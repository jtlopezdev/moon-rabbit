// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalWindowController {
    func receive(_ event: TerminalSessionEvent, from pane: TerminalPane) {
        pane.receive(event) { update in
            // Apply the badge before notifying the picker so a nested update wins.
            updateTabBadge(using: update)
            return attentionPresentation(for: pane)
        }
        switch event {
        case .bell:
            receiveBell(from: pane)
        case .launchFailed:
            updateTabBadge()
            updateTitle(for: pane)
        case .titleChanged, .programStatusesChanged, .exited:
            updateTitle(for: pane)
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
        onKeyboardFocusChanged?(nil)
        refreshVisibleTabGroupDirectoryTitles()
        acknowledgeViewedPane()
    }

    func windowDidResignKey(_: Notification) { onKeyboardFocusChanged?(terminalWindow) }

    func windowWillBeginSheet(_: Notification) { onKeyboardFocusChanged?(terminalWindow) }

    func windowDidEndSheet(_: Notification) { onKeyboardFocusChanged?(nil) }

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

    func updateTitle(for pane: TerminalPane) {
        guard pane === activePane else { return }
        terminalWindow?.setTerminalTitle(pane.tabTitle(homeDirectory: homeDirectory))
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
