// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Native menu tracking can overlap a job exit, a tab switch or a fresh
/// choice. Never rebuild the target from the key window at dispatch.
@MainActor
final class TerminalDraftMenu: NSObject, NSMenuItemValidation {
    static let chooseTitle = "Use This Pane for Drafts"
    static let disconnectTitle = "Disconnect Drafts"
    private weak var pairing: TerminalDraftPairing?
    private let generation: UInt64
    private let choice: TerminalDraftRecipient?

    private init(_ pairing: TerminalDraftPairing, choice: TerminalDraftRecipient?) {
        self.pairing = pairing
        generation = pairing.generation
        self.choice = choice
    }

    static func install(in menu: NSMenu, delegate: TerminalApplicationDelegate) {
        menu.delegate = delegate
        menu.addItem(withTitle: CodexPairCommand.title, action: nil, keyEquivalent: "")
        menu.addItem(withTitle: chooseTitle, action: nil, keyEquivalent: "")
        menu.addItem(withTitle: disconnectTitle, action: nil, keyEquivalent: "").isHidden = true
    }

    static func update(_ menu: NSMenu, pairing: TerminalDraftPairing?) {
        CodexPairCommand.update(menu, pairing: pairing)
        guard let choose = menu.item(withTitle: chooseTitle),
            let disconnect = menu.item(withTitle: disconnectTitle)
        else { return }
        pairing?.refresh()
        let candidate = pairing?.candidate()
        let selected = candidate?.pane != nil && pairing?.recipient?.pane === candidate?.pane
        choose.state = selected ? .on : .off
        let command = candidate.flatMap { choice in
            pairing.map { TerminalDraftMenu($0, choice: choice) }
        }
        set(choose, command: command)
        disconnect.isHidden = pairing?.recipient == nil
        set(disconnect, command: pairing.map { TerminalDraftMenu($0, choice: nil) })
    }

    static func addDisconnect(to menu: NSMenu, pairing: TerminalDraftPairing) {
        guard pairing.recipient != nil else { return }
        menu.addItem(.separator())
        let item = menu.addItem(withTitle: "Disconnect", action: nil, keyEquivalent: "")
        set(item, command: TerminalDraftMenu(pairing, choice: nil))
    }

    static func contextualItem(_ pairing: TerminalDraftPairing?) -> NSMenuItem? {
        guard let pairing, let choice = pairing.candidate() else { return nil }
        pairing.refresh()
        let selected = pairing.recipient?.pane === choice.pane
        let item = NSMenuItem(
            title: selected ? disconnectTitle : chooseTitle, action: nil, keyEquivalent: "")
        set(item, command: TerminalDraftMenu(pairing, choice: selected ? nil : choice))
        return item
    }

    private static func set(_ item: NSMenuItem, command: TerminalDraftMenu?) {
        item.representedObject = command
        item.target = command
        item.action = command == nil ? nil : #selector(performCommand(_:))
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let pairing, pairing.generation == generation else { return false }
        if let choice { return pairing.canChoose(choice) }
        return pairing.canAct && pairing.recipient != nil
    }

    @objc private func performCommand(_ sender: NSMenuItem) {
        guard validateMenuItem(sender) else { return }
        if let choice { pairing?.choose(choice) } else { pairing?.disconnect() }
    }
}
