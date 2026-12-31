// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension NSMenu {
    // A nil target lets AppKit follow the responder chain.
    @discardableResult
    func addCommand(
        _ title: String, _ action: Selector? = nil, key: String = "", target: AnyObject? = nil
    ) -> NSMenuItem {
        let item = addItem(withTitle: title, action: action, keyEquivalent: key)
        if let target { item.target = target }
        return item
    }

    func addSubmenu(_ child: NSMenu) {
        let item = NSMenuItem(title: child.title, action: nil, keyEquivalent: "")
        item.submenu = child
        addItem(item)
    }
}

/// Bind a family of choices to one selector. AppKit still owns target dispatch
/// and validation. Each item carries its own strongly typed payload.
@MainActor
struct MenuChoices<Value> {
    let menu: NSMenu
    let target: AnyObject
    let action: Selector

    @discardableResult
    func add(_ title: String, _ value: Value, key: String = "", checked: Bool? = nil) -> NSMenuItem
    {
        let item = menu.addCommand(title, action, key: key, target: target)
        item.representedObject = value
        if let checked { item.state = checked ? .on : .off }
        return item
    }
}

extension TerminalApplicationDelegate {
    var activeController: TerminalWindowController? { activeController(in: windowSelection()) }

    func activeController(in selection: TerminalWindowSelection) -> TerminalWindowController? {
        if let panel = panePicker?.window, selection.key === panel { return nil }
        return selection.frontCommandWindow(in: controllers)?.windowController
            as? TerminalWindowController
    }

    func canOpenTab(from source: TerminalWindowController?) -> Bool {
        if let panel = panePicker?.window, windowSelection().key === panel { return false }
        return isRunning && pendingClosePrompt == nil
            && source?.window?.canRevealTerminalTab != false
    }
}

extension TerminalApplicationDelegate {
    func makeMenu(windowMenu: NSMenu) -> NSMenu {
        let menu = TerminalMainMenu { [weak self] windowNumber in
            self?.canNavigatePrompt(in: windowNumber) == true
        }
        let application = makeApplicationMenu()
        for submenu in [application, makeFileMenu(), makeEditMenu(), makeViewMenu(), windowMenu] {
            menu.addSubmenu(submenu)
        }
        return menu
    }

    private func canNavigatePrompt(in windowNumber: Int) -> Bool {
        guard let controller = activeController, let window = controller.window,
            let session = controller.focusedCommandSession
        else { return false }
        let isSourceWindow =
            windowNumber > 0 ? window.windowNumber == windowNumber : window.isKeyWindow
        return isSourceWindow && session.supportsSemanticHistory && session.hasScrollableHistory
    }

    private func makeFileMenu() -> NSMenu {
        let file = NSMenu(title: "File")
        file.addCommand("New Window", #selector(newWindow(_:)), key: "n", target: self)
        file.addCommand("New Tab", #selector(newWindowForTab(_:)), key: "t", target: self)
        let split = MenuChoices<SplitDirection>(
            menu: file, target: self, action: #selector(splitPane(_:)))
        split.add("Split Right", .right, key: "d")
        split.add("Split Below", .below, key: "D")
        file.addCommand("Close", #selector(closeFromMenu(_:)), key: "w", target: self)
        file.addItem(.separator())
        let export = file.addCommand(
            "Export Scrollback…", #selector(exportScrollback(_:)), key: "s", target: self)
        export.keyEquivalentModifierMask = [.command, .shift]
        return file
    }

    private func makeEditMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addCommand("Copy", #selector(NSText.copy(_:)), key: "c")
        edit.addCommand("Paste", #selector(NSText.paste(_:)), key: "v")
        edit.addCommand("Insert File Paths…", #selector(insertFilePaths(_:)), target: self)
        edit.addCommand("Select All", #selector(NSText.selectAll(_:)), key: "a")
        edit.addCommand("Clear Scrollback", #selector(clearScrollback(_:)), key: "k", target: self)
        if copyActivity != nil {
            addReadingCommands(to: edit)
        }
        edit.addSubmenu(makeFindMenu())
        return edit
    }

    @objc func findInTerminal(_ sender: NSMenuItem) {
        if let reader = focusedReader { return reader.find(sender) }
        guard let controller = activeController, controller.paneCommandSession != nil else {
            return
        }
        guard let activity = copyActivity, let action = liveFindAction(sender) else {
            controller.paneCommandSession?.find(sender)
            return
        }
        activity.runtime.measure(action) {
            (controller.paneCommandSession?.find(sender), .dispatched)
        }
    }

    private enum CloseMenuTarget {
        case reading(TerminalReading)
        case pane(TerminalWindowController)
        case window(NSWindow)
    }

    private var closeMenuTarget: CloseMenuTarget? {
        let selection = windowSelection()
        let key = selection.key
        guard
            let window = key?.sheetParent ?? key
                ?? selection.frontCommandWindow(in: controllers)
        else { return nil }
        if let reader = (window as? TerminalWindow)?.sharingSidebar?.focused,
            window.attachedSheet == nil
        {
            return .reading(reader)
        }
        if let controller = window.windowController as? TerminalWindowController {
            return controller.canCloseFocusedPane ? .pane(controller) : nil
        }
        guard window.attachedSheet == nil, window.styleMask.contains(.closable) else { return nil }
        return .window(window)
    }

    var canCloseFromMenu: Bool { closeMenuTarget != nil }

    @objc func closeFromMenu(_ sender: Any?) {
        switch closeMenuTarget {
        case .reading(let reader): reader.close()
        case .pane(let controller): controller.closeFocusedPane()
        case .window(let window): window.performClose(sender)
        case nil: break
        }
    }
}

private final class TerminalMainMenu: NSMenu {
    private let canNavigatePrompt: @MainActor @Sendable (Int) -> Bool

    init(canNavigatePrompt: @escaping @MainActor @Sendable (Int) -> Bool) {
        self.canNavigatePrompt = canNavigatePrompt
        super.init(title: "")
    }

    required init(coder: NSCoder) {
        canNavigatePrompt = { _ in false }
        super.init(coder: coder)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers
        if modifiers == .command,
            key == TerminalHistoryAction.previousPromptKey
                || key == TerminalHistoryAction.nextPromptKey
        {
            let windowNumber = event.windowNumber
            let canNavigatePrompt = self.canNavigatePrompt
            // NSMenu can claim the key even when the corresponding item is unavailable.
            // AppKit checks application key equivalents on the main thread.
            guard MainActor.assumeIsolated({ canNavigatePrompt(windowNumber) }) else {
                return false
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

extension TerminalApplicationDelegate {
    func makeFindMenu() -> NSMenu {
        let menu = NSMenu(title: "Find")
        func add(_ title: String, key: String, action: NSFindPanelAction) {
            let selector =
                action == .setFindString
                ? #selector(useSelectionForFind(_:)) : #selector(findInTerminal(_:))
            menu.addCommand(title, selector, key: key, target: self).tag = Int(action.rawValue)
        }
        add("Find…", key: "f", action: .showFindPanel)
        add("Find Next", key: "g", action: .next)
        add("Find Previous", key: "G", action: .previous)
        add("Use Selection for Find", key: "e", action: .setFindString)
        return menu
    }
}
