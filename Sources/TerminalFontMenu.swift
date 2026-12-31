// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
final class TerminalFontMenu: NSObject, NSMenuDelegate {
    private let menu = NSMenu(title: "Terminal Font")
    private let preference: TerminalFontPreference
    private weak var application: TerminalApplicationDelegate?

    init(preference: TerminalFontPreference) {
        self.preference = preference
        super.init()
        menu.delegate = self
    }

    func makeMenu(for application: TerminalApplicationDelegate) -> NSMenu {
        self.application = application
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
        let fonts = MenuChoices<TerminalFontChoice>(
            menu: menu, target: self, action: #selector(chooseFont(_:)))
        fonts.add(TerminalFontChoice.system.title, .system, checked: selected == .system)
        menu.addItem(.separator())
        for choice in installed { fonts.add(choice.title, choice, checked: choice == selected) }
    }

    @objc private func chooseFont(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? TerminalFontChoice,
            let font = preference.select(choice)
        else { return }
        for pane in application?.controllers.flatMap(\.terminalPanes) ?? []
        where !pane.session.isClosed {
            pane.session.applyFont(font)
        }
    }
}

@MainActor
struct TerminalFontPreference {
    private static let key = "terminalFontFamily"
    let defaults: UserDefaults

    var selected: (choice: TerminalFontChoice, font: NSFont) {
        let choice = TerminalFontChoice(family: defaults.string(forKey: Self.key))
        if let font = font(for: choice) { return (choice, font) }
        return (.system, Self.systemFont)
    }

    func select(_ choice: TerminalFontChoice) -> NSFont? {
        guard let font = font(for: choice) else { return nil }
        defaults.set(choice.family, forKey: Self.key)
        return font
    }

    static var systemFont: NSFont {
        .monospacedSystemFont(ofSize: CGFloat(TerminalTextZoom.defaultSize), weight: .regular)
    }

    func font(for choice: TerminalFontChoice) -> NSFont? {
        guard let family = choice.family else { return Self.systemFont }
        let size = CGFloat(TerminalTextZoom.defaultSize)
        let font = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size)
        guard let font, font.familyName == family, font.isFixedPitch else { return nil }
        return font
    }
}
