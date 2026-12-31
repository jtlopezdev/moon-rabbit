// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

private enum EvidenceDestination {
    case source(EvidenceReceipt)
    case passage(EvidencePassage)
    case details(EvidencePassage)
}

extension EvidenceVisit {
    func menuButton() -> NSPopUpButton {
        let picker = EvidenceSourcePicker(frame: .zero, pullsDown: true)
        let title = displayed?.title ?? "Choose Source"
        picker.controlSize = .small
        picker.addItem(withTitle: title)
        picker.setAccessibilityLabel("Source")
        picker.setAccessibilityValue(title)
        picker.toolTip = displayed?.menuName ?? "Choose a reviewed source"
        picker.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        guard let menu = picker.menu else { return picker }
        sourcePicker = picker
        let items = MenuChoices<EvidenceDestination>(
            menu: menu, target: self, action: #selector(choose(_:)))
        if let passage = displayed, passage.source?.command != nil {
            items.add("Command and exit status", .details(passage))
            menu.addItem(.separator())
        }
        for choice in choices { items.add(choice.menuName, .passage(choice)) }
        if !choices.isEmpty { menu.addItem(.separator()) }
        for run in scope { items.add(run.name, .source(run)) }
        items.add(EvidenceQuote.selection, .passage(EvidencePassage(selection: selection)))
        return picker
    }

    @objc private func choose(_ item: NSMenuItem) {
        guard isCurrent, let menu = sourcePicker?.menu, item.menu === menu,
            let action = item.representedObject as? EvidenceDestination
        else { return }
        switch action {
        case .passage(let passage): open(passage)
        case .source(let run): browse(run)
        case .details(let passage):
            guard let details = passage.details else { return }
            message(details, choices: [passage])
        }
    }
}
