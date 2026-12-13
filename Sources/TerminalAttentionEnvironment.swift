// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
struct TerminalAttentionEnvironment {
    var isApplicationActive: @MainActor () -> Bool = { NSApplication.shared.isActive }
    var keyWindow: @MainActor () -> NSWindow? = { NSApplication.shared.keyWindow }
    var requestDockAttention: @MainActor () -> Void = {
        _ = NSApplication.shared.requestUserAttention(.informationalRequest)
    }

    var keyTerminalWindow: TerminalWindow? {
        let key = keyWindow()
        return (key?.sheetParent ?? key) as? TerminalWindow
    }

    func exposure(in window: TerminalWindow?, paneIsActive: Bool) -> TerminalPaneExposure {
        let selected = window?.tabGroup?.selectedWindow ?? window
        return TerminalPaneExposure(
            applicationIsActive: isApplicationActive(),
            windowIsKey: window != nil && keyTerminalWindow === window && selected === window,
            paneIsActive: paneIsActive)
    }
}

// One pane's display value for the duration of a synchronous refresh.
struct TerminalPaneAttention {
    let paneID: UUID
    let indicator: TerminalTabIndicator?
}

extension TerminalPane {
    var tabIndicator: TerminalTabIndicator? {
        let episodes = attentionEpisodes
        return terminalTabIndicator(
            needsInput: episodes[.needsInput] != nil, hasReadyResult: episodes[.resultReady] != nil)
    }

    func tabIndicator(using update: TerminalPaneAttention?) -> TerminalTabIndicator? {
        // A captured nil clears the indicator. Only other panes need a fresh read.
        guard let update, update.paneID == notificationID else { return tabIndicator }
        return update.indicator
    }
}

extension TerminalApplicationDelegate {
    func receivePaneNotification(_ event: TerminalPaneNotification, from pane: TerminalPane) {
        switch event {
        case .attentionChanged(let update, let presentation):
            refreshAttentionDockBadge(using: update)
            refreshPanePicker(using: update)
            notifications?.attentionChanged(in: pane, presentation: presentation)
        case .contextChanged:
            refreshPanePicker()
        case .requested(let message):
            notifications?.request(message, from: pane)
        }
    }

    private func refreshAttentionDockBadge(using update: TerminalPaneAttention) {
        let count = controllers.lazy.flatMap(\.terminalPanes).filter {
            $0.tabIndicator(using: update) == .needsInput
        }.count
        let label = TerminalAttentionPresentation.dockBadgeLabel(blockedPaneCount: count)
        let tile = NSApplication.shared.dockTile
        if tile.badgeLabel != label { tile.badgeLabel = label }
    }
}
