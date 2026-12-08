// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalApplicationDelegate {
    @objc func jumpToNextNeedsInput(_ sender: Any?) {
        let panes = controllersInTabOrder.flatMap {
            controller -> [(view: NSView, needsInput: Bool, window: NSWindow)] in
            guard let window = controller.window else { return [] }
            let acceptsFocus = window.attachedSheet == nil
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
        for controller in controllers {
            guard let pane = controller.terminalPanes.first(where: { $0.notificationID == id }),
                !pane.session.isClosed, let window = controller.window,
                window.attachedSheet == nil, window.tabGroup?.selectedWindow?.attachedSheet == nil
            else { continue }
            NSApplication.shared.activate()
            if window.isMiniaturized { window.deminiaturize(nil) }
            focusPane(pane.view, in: window)
            return
        }
    }

    private func focusPane(_ view: NSView, in window: NSWindow) {
        window.tabGroup?.selectedWindow = window
        window.makeKeyAndOrderFront(nil)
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
