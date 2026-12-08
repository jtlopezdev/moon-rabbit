// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalApplicationDelegate: NSMenuDelegate {
    func makeTerminalFontMenu() -> NSMenu {
        let menu = NSMenu(title: "Terminal Font")
        menu.delegate = self
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let selected = fontPreference.selected.choice
        let families = NSFontManager.shared.availableFontFamilies.sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
        let installed = families.map { TerminalFontChoice(family: $0) }.filter {
            fontPreference.font(for: $0) != nil
        }
        menu.removeAllItems()
        addFont(.system, selected: selected, to: menu)
        menu.addItem(.separator())
        for choice in installed { addFont(choice, selected: selected, to: menu) }
    }

    private func addFont(
        _ choice: TerminalFontChoice, selected: TerminalFontChoice, to menu: NSMenu
    ) {
        let item = menu.addItem(
            withTitle: choice.title, action: #selector(chooseFont(_:)),
            keyEquivalent: "")
        item.target = self
        item.representedObject = choice
        item.state = choice == selected ? .on : .off
    }

    @objc private func chooseFont(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? TerminalFontChoice,
            let font = fontPreference.select(choice)
        else { return }
        for pane in controllers.flatMap(\.terminalPanes) { pane.session.applyFont(font) }
    }
}
