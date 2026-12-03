import AppKit

enum TerminalHistoryAction {
    case previousPrompt
    case nextPrompt
    case selectLastCommandOutput
}

extension TerminalApplicationDelegate {
    func makeViewMenu() -> NSMenu {
        let view = NSMenu(title: "View")
        view.addItem(withTitle: "Theme", action: nil, keyEquivalent: "").submenu = makeThemeMenu()
        view.addItem(.separator())
        let increase = #selector(increaseTextSize(_:))
        view.addItem(withTitle: "Increase Text Size", action: increase, keyEquivalent: "+").target =
            self
        let alias = view.addItem(
            withTitle: "Increase Text Size", action: increase, keyEquivalent: "=")
        alias.target = self
        alias.isHidden = true
        alias.allowsKeyEquivalentWhenHidden = true
        view.addItem(
            withTitle: "Decrease Text Size", action: #selector(decreaseTextSize(_:)),
            keyEquivalent: "-"
        ).target = self
        view.addItem(
            withTitle: "Reset Text Size", action: #selector(resetTextSize(_:)), keyEquivalent: "0"
        ).target = self
        view.addItem(.separator())
        addHistoryItems(to: view)
        return view
    }

    private func makeThemeMenu() -> NSMenu {
        let menu = NSMenu(title: "Theme")
        for theme in TerminalTheme.allCases {
            let item = menu.addItem(
                withTitle: theme.title, action: #selector(chooseTheme(_:)), keyEquivalent: "")
            item.representedObject = theme
            item.target = self
            item.state = theme == themePreference.selected ? .on : .off
        }
        return menu
    }

    @objc private func chooseTheme(_ sender: NSMenuItem) {
        guard let theme = sender.representedObject as? TerminalTheme,
            theme != themePreference.selected
        else { return }
        themePreference.select(theme)
        for controller in controllers { controller.applyTheme(theme) }
        for item in sender.menu?.items ?? [] { item.state = item === sender ? .on : .off }
    }

    private func addHistoryItems(to menu: NSMenu) {
        menu.addItem(
            withTitle: "Previous Prompt", action: #selector(previousPrompt(_:)), keyEquivalent: ""
        ).target = self
        menu.addItem(
            withTitle: "Next Prompt", action: #selector(nextPrompt(_:)), keyEquivalent: ""
        ).target = self
        menu.addItem(
            withTitle: "Select Last Command Output", action: #selector(selectLastCommandOutput(_:)),
            keyEquivalent: ""
        ).target = self
    }

    @objc private func increaseTextSize(_ sender: Any?) { activeController?.zoomText(.increase) }
    @objc private func decreaseTextSize(_ sender: Any?) { activeController?.zoomText(.decrease) }
    @objc private func resetTextSize(_ sender: Any?) { activeController?.zoomText(.reset) }

    @objc private func previousPrompt(_ sender: Any?) {
        activeController?.performHistoryAction(.previousPrompt)
    }

    @objc private func nextPrompt(_ sender: Any?) {
        activeController?.performHistoryAction(.nextPrompt)
    }

    @objc private func selectLastCommandOutput(_ sender: Any?) {
        activeController?.performHistoryAction(.selectLastCommandOutput)
    }
}
