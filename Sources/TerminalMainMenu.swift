// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalApplicationDelegate {
    var activeController: TerminalWindowController? {
        let application = NSApplication.shared
        let window =
            application.keyWindow ?? application.mainWindow ?? application.orderedWindows.first
        return window?.windowController as? TerminalWindowController
    }
}

extension TerminalApplicationDelegate {
    func makeMenu(windowMenu: NSMenu) -> NSMenu {
        let menu = NSMenu()
        let application = makeApplicationMenu()
        for submenu in [application, makeFileMenu(), makeEditMenu(), makeViewMenu(), windowMenu] {
            let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
            item.submenu = submenu
            menu.addItem(item)
        }
        return menu
    }

    private func makeFileMenu() -> NSMenu {
        let file = NSMenu(title: "File")
        file.addItem(
            withTitle: "New Window", action: #selector(newWindow(_:)), keyEquivalent: "n"
        ).target = self
        file.addItem(
            withTitle: "New Tab", action: #selector(newWindowForTab(_:)), keyEquivalent: "t"
        ).target = self
        addSplitItems(to: file)
        file.addItem(
            withTitle: "Close", action: #selector(closeFocusedPane(_:)), keyEquivalent: "w"
        ).target = self
        file.addItem(.separator())
        let export = #selector(SystemAppearanceTerminalView.exportTerminalScrollback(_:))
        file.addItem(withTitle: "Export Scrollback…", action: export, keyEquivalent: "s")
            .keyEquivalentModifierMask = [.command, .shift]
        return file
    }

    private func addSplitItems(to menu: NSMenu) {
        let action = #selector(splitPane(_:))
        let right = menu.addItem(withTitle: "Split Right", action: action, keyEquivalent: "d")
        right.target = self
        right.representedObject = SplitDirection.right
        let below = menu.addItem(withTitle: "Split Below", action: action, keyEquivalent: "D")
        below.target = self
        below.representedObject = SplitDirection.below
    }

    @objc private func closeFocusedPane(_ sender: Any?) {
        activeController?.closeFocusedPane()
    }
}
