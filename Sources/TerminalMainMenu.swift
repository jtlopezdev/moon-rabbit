// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalApplicationDelegate {
    var activeController: TerminalWindowController? {
        windowSelection().frontController(in: controllers)
    }

    var canOpenTabFromMenu: Bool { canOpenTab(from: activeController) }

    func canOpenTab(from source: TerminalWindowController?) -> Bool {
        isRunning && pendingClosePrompt == nil && source?.window?.canRevealTerminalTab != false
    }
}

extension TerminalApplicationDelegate {
    func makeMenu(windowMenu: NSMenu) -> NSMenu {
        let menu = TerminalMainMenu()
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
        let export = file.addItem(
            withTitle: "Export Scrollback…", action: #selector(exportScrollback(_:)),
            keyEquivalent: "s")
        export.target = self
        export.keyEquivalentModifierMask = [.command, .shift]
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
        edit.addItem(
            withTitle: "Clear Scrollback", action: #selector(clearScrollback(_:)),
            keyEquivalent: "k"
        ).target = self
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

private final class TerminalMainMenu: NSMenu {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers
        if modifiers == .command,
            key == TerminalHistoryAction.previousPromptKey
                || key == TerminalHistoryAction.nextPromptKey
        {
            let windowNumber = event.windowNumber
            // AppKit and SwiftTerm check application key equivalents on the main thread.
            guard MainActor.assumeIsolated({ TerminalMainMenu.canNavigatePrompt(in: windowNumber) })
            else {
                return false
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    @MainActor
    private static func canNavigatePrompt(in windowNumber: Int) -> Bool {
        // A menu can claim a key equivalent even when the item is unavailable.
        let application = NSApplication.shared
        let window =
            windowNumber > 0
            ? application.window(withWindowNumber: windowNumber)
            : application.keyWindow
        let controller = window?.windowController as? TerminalWindowController
        return controller?.focusedCommandSession?.hasScrollableHistory == true
    }
}

extension TerminalApplicationDelegate {
    func makeFindMenu() -> NSMenu {
        let menu = NSMenu(title: "Find")
        addFindItem("Find…", action: .showFindPanel, key: "f", to: menu)
        addFindItem("Find Next", action: .next, key: "g", to: menu)
        addFindItem("Find Previous", action: .previous, key: "G", to: menu)
        let selection = menu.addItem(
            withTitle: "Use Selection for Find",
            action: #selector(useSelectionForFind(_:)),
            keyEquivalent: "e")
        selection.target = self
        selection.tag = Int(NSFindPanelAction.setFindString.rawValue)
        return menu
    }

    private func addFindItem(
        _ title: String, action: NSFindPanelAction, key: String, to menu: NSMenu
    ) {
        let item = menu.addItem(
            withTitle: title, action: #selector(findInTerminal(_:)), keyEquivalent: key)
        item.target = self
        item.tag = Int(action.rawValue)
    }
}
