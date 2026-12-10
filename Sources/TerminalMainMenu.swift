// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalApplicationDelegate {
    var activeController: TerminalWindowController? {
        windowSelection().frontController(in: controllers)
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
            withTitle: "Close", action: #selector(closeFromMenu(_:)), keyEquivalent: "w"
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

    private func makeEditMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(
            withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let clear = #selector(SystemAppearanceTerminalView.clearTerminalScrollback(_:))
        edit.addItem(withTitle: "Clear Scrollback", action: clear, keyEquivalent: "k")
        edit.addItem(withTitle: "Find", action: nil, keyEquivalent: "").submenu = makeFindMenu()
        return edit
    }

    @objc func findInTerminal(_ sender: NSMenuItem) {
        activeController?.findInTerminal(sender)
    }

    private enum CloseMenuTarget {
        case pane(TerminalWindowController)
        case window(NSWindow)
    }

    private var closeMenuTarget: CloseMenuTarget? {
        let selection = windowSelection()
        let key = selection.key
        guard
            let window = key?.sheetParent ?? key
                ?? selection.frontController(in: controllers)?.window
        else { return nil }
        if let controller = window.windowController as? TerminalWindowController {
            return controller.canCloseFocusedPane ? .pane(controller) : nil
        }
        guard window.attachedSheet == nil, window.styleMask.contains(.closable) else { return nil }
        return .window(window)
    }

    var canCloseFromMenu: Bool { closeMenuTarget != nil }

    @objc func closeFromMenu(_ sender: Any?) {
        switch closeMenuTarget {
        case .pane(let controller): controller.closeFocusedPane()
        case .window(let window): window.performClose(sender)
        case nil: break
        }
    }
}
