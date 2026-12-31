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
        view.addSubmenu(makeThemeMenu())
        view.addSubmenu(fontMenu.makeMenu(for: self))
        view.addItem(.separator())
        let zoom = MenuChoices<TerminalTextZoom>(
            menu: view, target: self, action: #selector(zoomTerminalText(_:)))
        zoom.add("Increase Text Size", .increase, key: "+")
        let alias = zoom.add("Increase Text Size", .increase, key: "=")
        alias.isHidden = true
        alias.allowsKeyEquivalentWhenHidden = true
        zoom.add("Decrease Text Size", .decrease, key: "-")
        zoom.add("Reset Text Size", .reset, key: "0")
        view.addItem(.separator())
        let meta = view.addCommand(
            "Option as Meta for Text", #selector(toggleOptionAsMeta(_:)), key: "o", target: self)
        meta.keyEquivalentModifierMask = [.command, .option]
        view.addItem(.separator())
        addHistoryItems(to: view)
        return view
    }

    private func makeThemeMenu() -> NSMenu {
        let menu = NSMenu(title: "Theme")
        let selected = themePreference.selected
        let themes = MenuChoices<TerminalTheme>(
            menu: menu, target: self, action: #selector(chooseTheme(_:)))
        for theme in TerminalTheme.allCases {
            themes.add(theme.title, theme, checked: theme == selected)
        }
        return menu
    }

    @objc private func chooseTheme(_ sender: NSMenuItem) {
        guard let theme = sender.representedObject as? TerminalTheme else { return }
        themePreference.select(theme)
        for controller in controllers { controller.applyTheme(theme) }
        readers.applyTheme(theme)
        for item in sender.menu?.items ?? [] { item.state = item === sender ? .on : .off }
    }

    private func addHistoryItems(to menu: NSMenu) {
        let history = MenuChoices<TerminalHistoryAction>(
            menu: menu, target: self, action: #selector(navigateTerminalHistory(_:)))
        history.add(
            "Previous Prompt", .previousPrompt, key: TerminalHistoryAction.previousPromptKey)
        history.add("Next Prompt", .nextPrompt, key: TerminalHistoryAction.nextPromptKey)
        history.add("Return to Live", .returnToLive)
        history.add("Jump to Last Failed Command", .lastFailedCommand)
        history.add("Select Last Command Output", .selectLastCommandOutput)
    }

    private func viewCommandTarget(for item: NSMenuItem) -> (any TerminalSession)? {
        let selection = windowSelection()
        guard let controller = activeController(in: selection),
            let session = controller.paneCommandSession
        else { return nil }
        guard let action = item.representedObject as? TerminalHistoryAction else { return session }
        if action != .returnToLive { return session.supportsSemanticHistory ? session : nil }
        guard selection.key === controller.window,
            controller.focusedCommandSession?.isScrolledBack == true
        else { return nil }
        return controller.paneCommandSession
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
    // Keep selector lookup independent of menu construction. AppKit also asks about
    // contextual and dynamically rebuilt items, with their original targets and payloads.
    private typealias Availability = @MainActor (TerminalApplicationDelegate, NSMenuItem) -> Bool
    private static let availability: [Selector: Availability] = [
        #selector(closeFromMenu(_:)): { app, _ in app.canCloseFromMenu },
        #selector(jumpToNextNeedsInput(_:)): { app, _ in app.canJumpToNextNeedsInput },
        #selector(showPanePicker(_:)): { app, _ in app.canShowPanePicker },
        #selector(showCopyActivity(_:)): { app, _ in app.copyActivityWindow != nil },
        #selector(showEngineActivity(_:)): { app, _ in app.copyActivityWindow != nil },
        #selector(newWindowForTab(_:)): { app, _ in
            app.canOpenTab(from: app.activeController)
        },
        #selector(renameTab(_:)): { $0.validatedTabRenameWindow(for: $1) != nil },
        #selector(selectNumberedTab(_:)): { $0.numberedTab(for: $1) != nil },
        #selector(splitPane(_:)): { app, _ in app.activeController?.canSplit == true },
        #selector(focusOtherPane(_:)): { app, _ in
            app.activeController?.canFocusOtherPane == true
        },
        #selector(resizePane(_:)): { $0.paneResizeTarget(for: $1) != nil },
        #selector(zoomTerminalText(_:)): { $0.viewCommandTarget(for: $1) != nil },
        #selector(navigateTerminalHistory(_:)): { $0.viewCommandTarget(for: $1) != nil },
        #selector(keepVisibleText(_:)): { app, _ in app.readingSource != nil },
        #selector(keepSelection(_:)): { app, _ in app.hasReadingSelection },
        #selector(shareSelection(_:)): { app, _ in app.hasReadingSelection },
        #selector(revealEvidence(_:)): { app, _ in app.hasReadingSelection },
        #selector(askAboutSelection(_:)): { app, _ in
            app.keptQuestionSource != nil || app.checkedQuestionSource != nil
                || app.hasReadingSelection
        },
        #selector(insertSharedSelection(_:)): { $0.canInsertShare($1) },
        #selector(switchSharingFocus(_:)): { app, _ in app.activeSharingSidebar != nil },
        #selector(findInTerminal(_:)): { app, _ in
            app.focusedReader != nil || app.activeController?.paneCommandSession != nil
        },
        #selector(useSelectionForFind(_:)): { app, _ in
            app.focusedReader?.hasTextSelection
                ?? (app.focusedCommandSession?.canUseSelectionForFind == true)
        },
        #selector(clearScrollback(_:)): { app, _ in
            app.focusedCommandSession?.hasScrollableHistory == true
        },
        #selector(exportScrollback(_:)): { app, _ in app.focusedSheetSource != nil },
        #selector(insertFilePaths(_:)): { app, _ in
            app.focusedSheetSource?.session.isRunning == true
        },
        #selector(toggleOptionAsMeta(_:)): { app, item in
            let session = app.focusedCommandSession
            item.state = session?.optionAsMetaKey == true ? .on : .off
            return session != nil
        },
    ]

    private var hasReadingSelection: Bool { readingSource?.session.selectionIsActive == true }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let action = item.action, let validate = Self.availability[action] else {
            return true
        }
        return validate(self, item)
    }
}

extension TerminalApplicationDelegate {
    func makeWindowMenu() -> NSMenu {
        let window = NSMenu(title: "Window")
        window.addCommand("Minimize", #selector(NSWindow.performMiniaturize(_:)), key: "m")
        window.addItem(.separator())
        addTabItems(to: window)
        window.addItem(.separator())
        window.addCommand("Focus Other Pane", #selector(focusOtherPane(_:)), key: "O", target: self)
        addPaneResizeItems(to: window)
        if copyActivity != nil { TerminalDraftMenu.install(in: window, delegate: self) }
        window.addCommand("Switch Pane…", #selector(showPanePicker(_:)), key: "P", target: self)
        window.addCommand(
            "Jump to Next Needs Input", #selector(jumpToNextNeedsInput(_:)), key: "U", target: self)
        return window
    }

    private func addTabItems(to window: NSMenu) {
        window.addCommand("Show Previous Tab", #selector(NSWindow.selectPreviousTab(_:)), key: "{")
        window.addCommand("Show Next Tab", #selector(NSWindow.selectNextTab(_:)), key: "}")
        window.addSubmenu(makeNumberedTabMenu())
        window.addItem(makeRenameTabItem())
        window.addCommand("Move Tab to New Window", #selector(NSWindow.moveTabToNewWindow(_:)))
        window.addCommand("Merge All Windows", #selector(NSWindow.mergeAllWindows(_:)))
    }

    private func makeNumberedTabMenu() -> NSMenu {
        let menu = NSMenu(title: "Select Tab")
        for digit in TerminalTabShortcut.digits {
            let title = digit == TerminalTabShortcut.lastDigit ? "Last Tab" : "Tab \(digit)"
            menu.addCommand(
                title, #selector(selectNumberedTab(_:)), key: String(digit), target: self
            ).tag = digit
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
