// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalWindowController {
    func updatePresentation(for event: TerminalSessionEvent, from pane: TerminalPane) {
        switch event {
        case .programStatusesChanged, .bell:
            updateTabBadge()
        case .exited, .launchFailed:
            updateTabBadge()
            updateTitle(for: pane)
        case .titleChanged:
            updateTitle(for: pane)
        case .directoryReported:
            refreshVisibleDirectoryTitle(from: pane)
        case .backgroundChanged:
            updateBackground(for: pane)
        }
    }

    func updateTabBadge() {
        let indicators = terminalPanes.compactMap(\.tabIndicator)
        let program = terminalTabIndicator(
            needsInput: indicators.contains(.needsInput),
            hasReadyResult: indicators.contains(.resultReady))
        let badge = terminalTabBadge(
            program: program, hasUnreadBell: terminalPanes.contains(where: \.hasUnreadBell))
        terminalWindow?.setTabBadge(badge)
    }

    func receiveBell(from pane: TerminalPane) -> Bool {
        guard !pane.session.isClosed else { return false }
        terminalWindow?.watchTabSelection()
        let exposure = terminalAttention.exposure(
            in: terminalWindow, paneIsActive: pane === activePane)
        let action = TerminalBellAction.receive(in: exposure, alreadyUnread: pane.hasUnreadBell)
        guard action != .ignore else { return false }
        pane.setBellUnread(true)
        if action == .markUnreadAndBounce { terminalAttention.requestDockAttention() }
        return true
    }

    func acknowledgeViewedBell() {
        guard activePane.hasUnreadBell,
            terminalAttention.exposure(in: terminalWindow, paneIsActive: true) == .viewed
        else { return }
        activePane.setBellUnread(false)
        updateTabBadge()
    }

    func windowDidChangeOcclusionState(_: Notification) { refreshVisibleTabGroupDirectoryTitles() }

    func windowDidBecomeKey(_: Notification) {
        refreshVisibleTabGroupDirectoryTitles()
        acknowledgeViewedBell()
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

    func refreshVisibleDirectoryTitle(from source: TerminalPane? = nil) {
        guard source == nil || source === activePane,
            terminalWindow?.canRefreshDirectoryTitle(isUnoccluded: isUnoccluded) == true
        else { return }
        if activePane.refreshDirectory() { updateTitle(for: activePane) }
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
        updateTitle(for: activePane)
        updateBackground(for: activePane)
        acknowledgeViewedBell()
    }
}
