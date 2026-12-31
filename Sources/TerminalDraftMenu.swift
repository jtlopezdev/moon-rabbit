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
        menu.addCommand(CodexPairCommand.title)
        menu.addCommand(chooseTitle)
        menu.addCommand(disconnectTitle).isHidden = true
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
        let item = menu.addCommand("Disconnect")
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

extension TerminalSelectionSharing: NSMenuDelegate {
    /// The saved selection owns these commands even when another pane has
    /// focus. Pressing a menu item never re-samples the live terminal.
    func selectionMenu() -> NSPopUpButton {
        let control = NSPopUpButton(frame: .zero, pullsDown: true)
        control.controlSize = .small
        control.isBordered = false
        control.font = .systemFont(ofSize: 13, weight: .semibold)
        control.addItem(withTitle: excerpt.lineCount == 1 ? "1 line" : "\(excerpt.lineCount) lines")
        control.menu?.delegate = self
        control.setAccessibilityLabel("Selection actions")
        control.setAccessibilityValue(label)
        control.toolTip = "Copy a reference, find text or return to the source"
        control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return control
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        while menu.numberOfItems > 1 { menu.removeItem(at: 1) }
        guard reader != nil else { return }
        let copy = menu.addCommand("Copy Reference", #selector(copyReference), target: self)
        copy.toolTip = reference.title
        menu.addCommand(sourceTitle, #selector(reveal), target: self)
        menu.addCommand("Find text or a reference", #selector(toggleFind), target: self)
        let wrap = menu.addCommand("Wrap lines", #selector(toggleWrap), target: self)
        wrap.keyEquivalent = "l"
        wrap.keyEquivalentModifierMask = [.command, .option]
        wrap.state = wrapButton?.state ?? .off
        menu.addItem(.separator())
        menu.addCommand("Close Shared Selection", #selector(closeDraft), target: self)
    }

    @objc private func toggleWrap() {
        guard let reader, reader.sidebar?.current === reader else { return }
        wrapButton?.performClick(nil)
    }
}

extension TerminalSelectionSharing {
    func updateTools(in sidebar: TerminalSharingSidebar?) {
        let pairedHost = sidebar?.panel != nil
        let split = (sidebar?.window as? TerminalWindow)?.splitDirection != nil
        standaloneTools?.isHidden = pairedHost || split
        splitTools.isHidden = pairedHost || !split
        for view in splitTools.arrangedSubviews { view.removeFromSuperview() }
        guard let sidebar, !splitTools.isHidden else { return }
        for view in sidebar.headerControls() { splitTools.addArrangedSubview(view) }
    }
}

extension TerminalSharingSidebar {
    func refreshTools() {
        current?.sharing?.updateTools(in: self)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if !isHiddenOrHasHiddenAncestor, modifiers == [.command, .option],
            event.charactersIgnoringModifiers == "l",
            let draft = focused?.sharing, draft.standaloneTools?.isHidden == true,
            let wrap = draft.wrapButton
        {
            wrap.performClick(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

}
