// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
final class TerminalFontMenu: NSObject, NSMenuDelegate {
    private let menu = NSMenu(title: "Terminal Font")
    private let preference: TerminalFontPreference
    private var onSelection: ((NSFont) -> Void)?

    init(preference: TerminalFontPreference) {
        self.preference = preference
        super.init()
        menu.delegate = self
    }

    func makeMenu(onSelection: @escaping (NSFont) -> Void) -> NSMenu {
        self.onSelection = onSelection
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        let selected = preference.selected.choice
        let families = NSFontManager.shared.availableFontFamilies.sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
        let installed = families.map { TerminalFontChoice(family: $0) }.filter {
            preference.font(for: $0) != nil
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
            let font = preference.select(choice)
        else { return }
        onSelection?(font)
    }
}

extension TerminalApplicationDelegate {
    func makeTerminalFontMenu() -> NSMenu {
        fontMenu.makeMenu { [weak self] font in
            for pane in self?.controllers.flatMap(\.terminalPanes) ?? []
            where !pane.session.isClosed {
                pane.session.applyFont(font)
            }
        }
    }
}
