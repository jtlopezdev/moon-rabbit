// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalWindow {
    override func sendEvent(_ event: NSEvent) {
        // AppKit can move focus to the clicked view before mouseDown. Only
        // a citation followed during this press should return to the old pane.
        if event.type == .leftMouseDown, event.modifierFlags.contains(.command),
            let controller = windowController as? TerminalWindowController,
            controller.draftPairing != nil, controller.focusedCommandSession != nil
        {
            let previous = citationOrigin
            citationOrigin = controller.activePane
            defer { citationOrigin = previous }
            return super.sendEvent(event)
        }
        // Focus even on an activation click. AppKit still decides whether to deliver the press.
        if event.type == .leftMouseDown, splitDirection != nil, attachedSheet == nil,
            event.modifierFlags.isDisjoint(with: [.command, .control])
        {
            focusPane(at: event.locationInWindow)
        }
        super.sendEvent(event)
    }

    override func makeKeyAndOrderFront(_ sender: Any?) {
        let wasVisible = isVisible
        super.makeKeyAndOrderFront(sender)
        if !wasVisible && isVisible && !isKeyWindow {
            (windowController as? TerminalWindowController)?.refreshVisibleTabGroupDirectoryTitles()
        }
    }

    @discardableResult
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        sharingSidebar?.panel?.prepareFocus(responder)
        let accepted = super.makeFirstResponder(responder)
        if accepted {
            onFirstResponderChanged?(firstResponder)
            let controller = windowController as? TerminalWindowController
            let checked = sharingSidebar?.panel?.visit?.selectedView
            titlebar.ask?.track(checked ?? controller?.focusedCommandSession?.view as? NSTextView)
        }
        return accepted
    }
}
