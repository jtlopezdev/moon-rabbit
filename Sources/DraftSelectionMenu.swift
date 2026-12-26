// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalSelectionSharing: NSMenuDelegate {
    /// The saved selection owns these commands even when another pane has
    /// focus. Pressing a menu item never re-samples the live terminal.
    func selectionMenu() -> NSPopUpButton {
        let control = NSPopUpButton(frame: .zero, pullsDown: true)
        control.controlSize = .small
        control.isBordered = false
        control.font = .systemFont(ofSize: 13, weight: .semibold)
        control.addItem(withTitle: label)
        control.menu?.delegate = self
        control.setAccessibilityLabel("Selection actions")
        control.setAccessibilityValue(label)
        control.toolTip = "Copy a reference, find text or return to the source"
        control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return control
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        while menu.numberOfItems > 1 { menu.removeItem(at: 1) }
        guard reader != nil else { return }
        let copy = add("Copy Reference", to: menu, action: #selector(copyReference))
        copy.toolTip = reference.title
        add("Show in Terminal", to: menu, action: #selector(reveal))
        add("Find text or a reference", to: menu, action: #selector(toggleFind))
        let wrap = add("Wrap lines", to: menu, action: #selector(toggleWrap))
        wrap.keyEquivalent = "l"
        wrap.keyEquivalentModifierMask = [.command, .option]
        wrap.state = wrapButton?.state ?? .off
        menu.addItem(.separator())
        add("Close Shared Selection", to: menu, action: #selector(closeDraft))
    }

    @discardableResult
    private func add(_ title: String, to menu: NSMenu, action: Selector) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func toggleWrap() {
        guard let reader, reader.sidebar?.current === reader else { return }
        wrapButton?.performClick(nil)
    }
}
