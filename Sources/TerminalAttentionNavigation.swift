// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalApplicationDelegate {
    var canJumpToNextNeedsInput: Bool {
        if case .quit = pendingClosePrompt { return false }
        return true
    }

    @objc func jumpToNextNeedsInput(_ sender: Any?) {
        guard canJumpToNextNeedsInput else { return }
        let panes = controllersInTabOrder.flatMap {
            controller -> [(view: NSView, needsInput: Bool, window: NSWindow)] in
            guard let window = controller.window else { return [] }
            let acceptsFocus = window.canRevealTerminalTab
            return controller.terminalPanes.map {
                (view: $0.view, needsInput: $0.needsInput && acceptsFocus, window: window)
            }
        }
        let activeView = activeController?.terminalView
        let current = panes.firstIndex { $0.view === activeView }
        guard let index = ProgramAttention.nextTab(after: current, in: panes.map(\.needsInput))
        else {
            return
        }
        focusPane(panes[index].view, in: panes[index].window)
    }

    func openAttentionPane(_ id: UUID) {
        guard let pane = terminalPane(id: id), !pane.session.isClosed,
            let window = pane.view.window, window.canRevealTerminalTab
        else { return }
        NSApplication.shared.activate()
        focusPane(pane.view, in: window)
    }

    func terminalPane(id: UUID) -> TerminalPane? {
        controllers.lazy.flatMap(\.terminalPanes).first { $0.notificationID == id }
    }

    private func focusPane(_ view: NSView, in window: NSWindow) {
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.revealTerminalTab()
        window.makeFirstResponder(view)
    }

    private var controllersInTabOrder: [TerminalWindowController] {
        // Keep window groups in creation order so changing focus doesn't reorder the cycle.
        var seenGroups = Set<ObjectIdentifier>()
        return controllers.flatMap { controller -> [TerminalWindowController] in
            guard let group = controller.window?.tabGroup else { return [controller] }
            guard seenGroups.insert(ObjectIdentifier(group)).inserted else { return [] }
            return group.windows.compactMap { $0.windowController as? TerminalWindowController }
        }
    }
}
