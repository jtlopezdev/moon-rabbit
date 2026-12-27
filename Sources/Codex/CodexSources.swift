// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

private enum CodexDestination {
    case source(CodexGrant)
    case passage(CodexPassage)
    case details(CodexPassage)
}

extension CodexVisit {
    func menuButton() -> NSPopUpButton {
        let picker = CodexSourcePicker(frame: .zero, pullsDown: true)
        let title = displayed?.title ?? "Choose Source"
        picker.controlSize = .small
        picker.addItem(withTitle: title)
        picker.setAccessibilityLabel("Source")
        picker.setAccessibilityValue(title)
        picker.toolTip = displayed?.menuName ?? "Choose a reviewed source"
        picker.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        guard let menu = picker.menu else { return picker }
        sourcePicker = picker
        if let passage = displayed, passage.command != nil {
            add("Command and exit status", to: menu, action: .details(passage))
            menu.addItem(.separator())
        }
        for choice in choices { add(choice.menuName, to: menu, action: .passage(choice)) }
        if !choices.isEmpty { menu.addItem(.separator()) }
        for grant in grants { add(grant.name, to: menu, action: .source(grant)) }
        add(CodexQuote.selection, to: menu, action: .passage(CodexPassage(selection: selection)))
        return picker
    }

    private func add(_ name: String, to menu: NSMenu, action: CodexDestination) {
        let item = menu.addItem(withTitle: name, action: #selector(choose(_:)), keyEquivalent: "")
        item.representedObject = action
        item.target = self
    }

    @objc private func choose(_ item: NSMenuItem) {
        guard isCurrent, let menu = sourcePicker?.menu, item.menu === menu,
            let action = item.representedObject as? CodexDestination
        else { return }
        switch action {
        case .passage(let passage): open(passage)
        case .source(let grant): browse(grant)
        case .details(let passage):
            guard let details = passage.details else { return }
            message(details, choices: [passage])
        }
    }
}
