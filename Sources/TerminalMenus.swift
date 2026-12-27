// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

enum TerminalHistoryAction {
    static let previousPromptKey = "\u{F700}"
    static let nextPromptKey = "\u{F701}"

    case previousPrompt
    case nextPrompt
    case returnToLive
    case lastFailedCommand
    case selectLastCommandOutput
}

extension TerminalApplicationDelegate {
    func makeViewMenu() -> NSMenu {
        let view = NSMenu(title: "View")
        view.addItem(withTitle: "Theme", action: nil, keyEquivalent: "").submenu = makeThemeMenu()
        view.addItem(withTitle: "Terminal Font", action: nil, keyEquivalent: "").submenu =
            makeTerminalFontMenu()
        view.addItem(.separator())
        addZoomItems(to: view)
        view.addItem(.separator())
        addOptionMetaItem(to: view)
        view.addItem(.separator())
        addHistoryItems(to: view)
        return view
    }

    private func addZoomItems(to menu: NSMenu) {
        let action = #selector(zoomTerminalText(_:))
        let commands: [(title: String, key: String, zoom: TerminalTextZoom)] = [
            ("Increase Text Size", "+", .increase),
            ("Increase Text Size", "=", .increase),
            ("Decrease Text Size", "-", .decrease),
            ("Reset Text Size", "0", .reset),
        ]
        for (title, key, zoom) in commands {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.target = self
            item.representedObject = zoom
            if key == "=" {
                item.isHidden = true
                item.allowsKeyEquivalentWhenHidden = true
            }
        }
    }

    private func addOptionMetaItem(to menu: NSMenu) {
        let item = menu.addItem(
            withTitle: "Option as Meta for Text", action: #selector(toggleOptionAsMeta(_:)),
            keyEquivalent: "o")
        item.target = self
        item.keyEquivalentModifierMask = [.command, .option]
    }

    private func makeThemeMenu() -> NSMenu {
        let menu = NSMenu(title: "Theme")
        let selected = themePreference.selected
        for theme in TerminalTheme.allCases {
            let item = menu.addItem(
                withTitle: theme.title, action: #selector(chooseTheme(_:)), keyEquivalent: "")
            item.representedObject = theme
            item.target = self
            item.state = theme == selected ? .on : .off
        }
        return menu
    }

    @objc private func chooseTheme(_ sender: NSMenuItem) {
        guard let theme = sender.representedObject as? TerminalTheme,
            theme != themePreference.selected
        else { return }
        themePreference.select(theme)
        for controller in controllers { controller.applyTheme(theme) }
        readers.applyTheme(theme)
        for item in sender.menu?.items ?? [] { item.state = item === sender ? .on : .off }
    }

    private func addHistoryItems(to menu: NSMenu) {
        let action = #selector(navigateTerminalHistory(_:))
        let commands: [(title: String, command: TerminalHistoryAction, key: String)] = [
            ("Previous Prompt", .previousPrompt, TerminalHistoryAction.previousPromptKey),
            ("Next Prompt", .nextPrompt, TerminalHistoryAction.nextPromptKey),
            ("Return to Live", .returnToLive, ""),
            ("Jump to Last Failed Command", .lastFailedCommand, ""),
            ("Select Last Command Output", .selectLastCommandOutput, ""),
        ]
        for (title, command, key) in commands {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.target = self
            item.representedObject = command
        }
    }

    private func viewCommandTarget(for item: NSMenuItem) -> TerminalWindowController? {
        let selection = windowSelection()
        guard let controller = activeController(in: selection), controller.canPerformPaneCommands
        else { return nil }
        guard let action = item.representedObject as? TerminalHistoryAction else {
            return controller
        }
        if action != .returnToLive {
            return controller.activePane.session.supportsSemanticHistory ? controller : nil
        }
        guard selection.key === controller.window,
            controller.focusedCommandSession?.isScrolledBack == true
        else { return nil }
        return controller
    }

    @objc private func zoomTerminalText(_ item: NSMenuItem) {
        guard let zoom = item.representedObject as? TerminalTextZoom else { return }
        viewCommandTarget(for: item)?.zoomText(zoom)
    }

    @objc private func navigateTerminalHistory(_ item: NSMenuItem) {
        guard let command = item.representedObject as? TerminalHistoryAction else { return }
        viewCommandTarget(for: item)?.performHistoryAction(command)
    }
}

extension TerminalApplicationDelegate: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(closeFromMenu(_:)): return canCloseFromMenu
        case #selector(jumpToNextNeedsInput(_:)): return canJumpToNextNeedsInput
        case #selector(showPanePicker(_:)): return canShowPanePicker
        case #selector(showCopyActivity(_:)), #selector(showEngineActivity(_:)):
            return copyActivityWindow != nil
        default:
            return validateReadingCommand(item) ?? validateTabMenuItem(item)
                ?? validatePaneMenuItem(item)
        }
    }

    private func validateTabMenuItem(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(newWindowForTab(_:)): return canOpenTabFromMenu
        case #selector(renameTab(_:)): return validatedTabRenameWindow(for: item) != nil
        case #selector(selectNumberedTab(_:)): return numberedTab(for: item) != nil
        default: return nil
        }
    }

    private func validatePaneMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(splitPane(_:)): return activeController?.canSplit == true
        case #selector(focusOtherPane(_:)): return activeController?.canFocusOtherPane == true
        case #selector(resizePane(_:)): return paneResizeTarget(for: item) != nil
        case #selector(zoomTerminalText(_:)),
            #selector(navigateTerminalHistory(_:)):
            return viewCommandTarget(for: item) != nil
        default: return validateFocusedTerminalCommand(item)
        }
    }
}

extension TerminalApplicationDelegate {
    func makeWindowMenu() -> NSMenu {
        let window = NSMenu(title: "Window")
        window.addItem(
            withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)),
            keyEquivalent: "m")
        window.addItem(.separator())
        addTabItems(to: window)
        window.addItem(.separator())
        window.addItem(
            withTitle: "Focus Other Pane", action: #selector(focusOtherPane(_:)), keyEquivalent: "O"
        ).target = self
        addPaneResizeItems(to: window)
        if copyActivity != nil { TerminalDraftMenu.install(in: window, delegate: self) }
        window.addItem(
            withTitle: "Switch Pane…", action: #selector(showPanePicker(_:)), keyEquivalent: "P"
        ).target = self
        window.addItem(
            withTitle: "Jump to Next Needs Input",
            action: #selector(jumpToNextNeedsInput(_:)),
            keyEquivalent: "U"
        ).target = self
        return window
    }

    private func addTabItems(to window: NSMenu) {
        window.addItem(
            withTitle: "Show Previous Tab", action: #selector(NSWindow.selectPreviousTab(_:)),
            keyEquivalent: "{")
        window.addItem(
            withTitle: "Show Next Tab", action: #selector(NSWindow.selectNextTab(_:)),
            keyEquivalent: "}")
        window.addItem(withTitle: "Select Tab", action: nil, keyEquivalent: "").submenu =
            makeNumberedTabMenu()
        window.addItem(makeRenameTabItem())
        window.addItem(
            withTitle: "Move Tab to New Window", action: #selector(NSWindow.moveTabToNewWindow(_:)),
            keyEquivalent: "")
        window.addItem(
            withTitle: "Merge All Windows", action: #selector(NSWindow.mergeAllWindows(_:)),
            keyEquivalent: "")
    }

    private func makeNumberedTabMenu() -> NSMenu {
        let menu = NSMenu(title: "Select Tab")
        for digit in TerminalTabShortcut.digits {
            let title = digit == TerminalTabShortcut.lastDigit ? "Last Tab" : "Tab \(digit)"
            let item = menu.addItem(
                withTitle: title, action: #selector(selectNumberedTab(_:)),
                keyEquivalent: String(digit))
            item.tag = digit
            item.target = self
        }
        return menu
    }

    private func numberedTab(for item: NSMenuItem) -> TerminalWindow? {
        guard pendingClosePrompt == nil, let source = activeController?.terminalWindow,
            source.canRevealTerminalTab, let group = source.tabGroup
        else { return nil }
        let windows = group.windows
        guard let index = TerminalTabShortcut.index(for: item.tag, tabCount: windows.count),
            let target = windows[index] as? TerminalWindow, target.canRevealTerminalTab
        else { return nil }
        return target
    }

    @objc private func selectNumberedTab(_ sender: NSMenuItem) {
        numberedTab(for: sender)?.revealTerminalTab()
    }

    @objc private func focusOtherPane(_ sender: Any?) {
        activeController?.focusOtherPane()
    }
}
