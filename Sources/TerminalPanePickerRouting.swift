// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalApplicationDelegate {
    var canShowPanePicker: Bool {
        isRunning && canJumpToNextNeedsInput
            && controllers.contains { !$0.activePane.session.isClosed }
    }

    @objc func showPanePicker(_ sender: Any?) {
        guard canShowPanePicker, panePicker?.isOpen != true else { return }
        if panePicker == nil {
            panePicker = TerminalPanePicker { [weak self] id in self?.revealPickedPane(id) == true }
        }
        for controller in controllers {
            for pane in controller.terminalPanes { pane.sampleShellDirectory() }
        }
        panePicker?.present(paneChoices(), from: windowSelection().key)
    }

    func refreshPanePicker(using update: TerminalPaneAttention? = nil) {
        guard let panePicker, panePicker.isOpen else { return }
        panePicker.refresh(paneChoices(using: update))
    }

    private func revealPickedPane(_ id: UUID) -> Bool {
        guard canShowPanePicker, let pane = terminalPane(id: id), !pane.session.isClosed,
            let window = pane.view.window, window.canRevealTerminalTab
        else { return false }
        focusPane(pane.view, in: window)
        return true
    }

    private func paneChoices(using update: TerminalPaneAttention? = nil) -> [TerminalPaneChoice] {
        controllersInTabOrder.flatMap { controller in
            controller.terminalPanes.compactMap { controller.paneChoice(for: $0, using: update) }
        }
    }
}

extension TerminalWindowController {
    fileprivate func paneChoice(
        for pane: TerminalPane, using update: TerminalPaneAttention?
    ) -> TerminalPaneChoice? {
        guard let window = terminalWindow, !pane.session.isClosed else { return nil }
        let presentation = attentionPresentation(for: pane)
        return TerminalPaneChoice(
            id: pane.notificationID,
            title: presentation.customTitle ?? pane.tabTitle(homeDirectory: homeDirectory).label,
            folder: pane.localFolderLabel(homeDirectory: homeDirectory),
            position: presentation.splitPosition,
            status: pane.tabIndicator(using: update), canReveal: window.canRevealTerminalTab)
    }

}
