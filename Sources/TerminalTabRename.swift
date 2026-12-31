// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalApplicationDelegate {
    private struct TabMenuTarget {
        weak var window: TerminalWindow?
    }

    func observeTabMenus() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(tabMenuWillOpen(_:)),
            name: NSMenu.didBeginTrackingNotification, object: nil)
    }

    @objc private func tabMenuWillOpen(_ notification: Notification) {
        guard let menu = notification.object as? NSMenu, menu.supermenu == nil else { return }
        let previous = menu.items.first {
            $0.target === self && $0.representedObject is TabMenuTarget
        }
        // AppKit targets Move Tab to New Window directly at the clicked tab.
        let move = menu.items.first { $0.action == #selector(NSWindow.moveTabToNewWindow(_:)) }
        guard let move, let window = move.target as? TerminalWindow,
            controllers.contains(where: { $0.window === window })
        else {
            if let previous { menu.removeItem(previous) }
            return
        }
        let item = previous ?? makeRenameTabItem()
        item.representedObject = TabMenuTarget(window: window)
        if previous == nil { menu.insertItem(item, at: menu.index(of: move)) }
    }

    func makeRenameTabItem() -> NSMenuItem {
        let item = NSMenuItem(
            title: "Rename Tab…", action: #selector(renameTab(_:)), keyEquivalent: "")
        item.target = self
        return item
    }

    func tabRenameTarget(for item: NSMenuItem) -> TerminalWindow? {
        // A closed context target must never fall back to the active tab.
        if let target = item.representedObject as? TabMenuTarget {
            return item.menu == nil ? nil : target.window
        }
        return activeController?.terminalWindow
    }

    func validatedTabRenameWindow(for item: NSMenuItem) -> TerminalWindow? {
        guard let window = tabRenameTarget(for: item),
            let controller = window.windowController as? TerminalWindowController,
            controller.paneCommandSession != nil,
            (window.tabGroup?.selectedWindow ?? window).canPresentSheet
        else { return nil }
        return window
    }

    @objc func renameTab(_ sender: NSMenuItem) {
        guard let window = validatedTabRenameWindow(for: sender) else { return }
        if sender.representedObject is TabMenuTarget { window.revealTerminalTab() }
        guard window.canPresentSheet else { return }
        presentRenameSheet(for: window)
    }

    private func presentRenameSheet(for window: TerminalWindow) {
        // Capture the latest name even when a title burst is still pending.
        if let owner = window.windowController as? TerminalWindowController {
            owner.updateTitle(for: owner.activePane)
        }
        let entry = NSTextField(string: window.title)
        entry.setFrameSize(NSSize(width: 260, height: entry.fittingSize.height))
        entry.setAccessibilityLabel("Tab name")
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Rename Tab"
        alert.informativeText = "Leave the name blank to use the automatic title."
        alert.accessoryView = entry
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1B}"
        alert.layout()
        alert.window.initialFirstResponder = entry
        alert.beginSheetModal(for: window) { [weak window] response in
            guard response == .alertFirstButtonReturn, let window,
                let controller = window.windowController as? TerminalWindowController,
                controller.terminalPanes.contains(where: { !$0.session.isClosed })
            else { return }
            window.setCustomTabTitle(entry.stringValue)
        }
    }
}
