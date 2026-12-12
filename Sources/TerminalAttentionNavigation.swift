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
        typealias Destination = (view: NSView, window: NSWindow, pane: AttentionPane)
        let destinations = controllersInTabOrder.flatMap { controller -> [Destination] in
            guard let window = controller.window else { return [] }
            let canReveal = window.canRevealTerminalTab
            return controller.terminalPanes.map {
                ($0.view, window, AttentionPane(needsInput: $0.needsInput, canReveal: canReveal))
            }
        }
        let selection = windowSelection()
        let activeView = activeController(in: selection)?.terminalView
        let current = destinations.firstIndex { $0.view === activeView }
        guard
            let index = AttentionPane.next(
                in: destinations.map(\.pane), active: current,
                activeHasKeyboardFocus: selection.key?.firstResponder === activeView)
        else { return }
        let destination = destinations[index]
        focusPane(destination.view, in: destination.window)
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

    func focusPane(_ view: NSView, in window: NSWindow) {
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.revealTerminalTab()
        window.makeFirstResponder(view)
    }

    var controllersInTabOrder: [TerminalWindowController] {
        // Keep window groups in creation order so changing focus doesn't reorder the cycle.
        var seenGroups = Set<ObjectIdentifier>()
        return controllers.flatMap { controller -> [TerminalWindowController] in
            guard let group = controller.window?.tabGroup else { return [controller] }
            guard seenGroups.insert(ObjectIdentifier(group)).inserted else { return [] }
            return group.windows.compactMap { $0.windowController as? TerminalWindowController }
        }
    }
}
