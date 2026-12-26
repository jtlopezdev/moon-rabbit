// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalDraftPanel {
    typealias Style = SharedSelectionStyle

    func editorBar() -> NSView {
        var items = sidebar.headerControls()
        let hide = button("Show Terminal", #selector(showTerminal))
        hide.image = NSImage(systemSymbolName: "chevron.up", accessibilityDescription: nil)
        hide.imagePosition = .imageOnly
        hide.toolTip = hide.title
        hide.setAccessibilityLabel(hide.title)
        hide.widthAnchor.constraint(equalToConstant: 25).isActive = true
        items.append(hide)
        return surface(items)
    }

    var collapsedTitle: String {
        if sidebar.hasMultipleReadings, let draft = sidebar.current?.sharing {
            return draft.excerpt.draftHint(question: draft.question.stringValue)
        }
        return sidebar.recipient?.position ?? "Disconnected"
    }

    func compactBar(_ title: String, insert: NSButton? = nil, keyboard: Bool = false) -> NSView {
        let show = button("Show Draft", #selector(showDraft))
        show.toolTip = "Reopen the current draft"
        var items: [NSView] = [label(title), NSView()]
        if !expanded && !keyboard {
            if insert == nil, sidebar.current?.sharing?.lastQueued != nil {
                items.append(button("Last queued", #selector(inspectLastQueued(_:))))
            }
            items.append(show)
        }
        if let insert {
            insert.isBordered = false
            insert.attributedTitle = NSAttributedString(
                string: insert.title,
                attributes: [
                    .foregroundColor: Style.onAccent,
                    .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
                ])
            let primary = Style.surface(Style.accent, containing: insert, radius: 7)
            primary.widthAnchor.constraint(equalToConstant: 112).isActive = true
            primary.heightAnchor.constraint(equalToConstant: 28).isActive = true
            items.append(primary)
        }
        return surface(items)
    }

    private func surface(_ items: [NSView]) -> NSView {
        let row = Style.row(items, height: DraftPaneLayout.bar)
        row.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        return Style.surface(Style.paper, containing: row)
    }

    private func label(_ title: String) -> NSTextField {
        let field = Style.label(title, size: 13, color: Style.ink, weight: .semibold)
        field.lineBreakMode = .byTruncatingTail
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    private func button(_ title: String, _ action: Selector) -> NSButton {
        let button = DraftButton(title: title, target: self, action: action)
        button.controlSize = .small
        return button
    }

}

extension TerminalSharingSidebar: NSMenuDelegate {
    func headerControls() -> [NSView] {
        guard let draft = current?.sharing else { return [] }
        return [draft.selectionMenu(), NSView(), destinationMenu()]
    }

    private func destinationMenu() -> NSPopUpButton {
        let control = NSPopUpButton(frame: .zero, pullsDown: true)
        control.controlSize = .small
        let title = recipient?.position ?? "Choose Pane"
        control.addItem(withTitle: title)
        control.menu?.delegate = self
        control.setAccessibilityLabel("Draft destination")
        control.setAccessibilityValue(title)
        control.toolTip =
            recipient == nil
            ? "Choose a pane for drafts without sending text"
            : "Change or disconnect the receiving pane"
        return control
    }

    private struct Change {
        let destination: TerminalDraftRecipient
        let generation: UInt64
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        while menu.numberOfItems > 1 { menu.removeItem(at: 1) }
        guard let pairing, pairing.canAct, let owner = pairing.controller,
            let direction = owner.terminalWindow?.splitDirection
        else { return }
        for (index, pane) in owner.terminalPanes.enumerated() {
            let label = direction.panePositionLabel(isPrimary: index == 0)
            let item = menu.addItem(withTitle: label, action: nil, keyEquivalent: "")
            if pane === pairing.recipient?.pane {
                item.state = .on
            } else if let target = TerminalDraftRecipient(pane: pane, position: label) {
                item.representedObject = Change(destination: target, generation: pairing.generation)
                item.action = #selector(change(_:))
                item.target = self
            } else {
                item.title = label + " (no running job)"
            }
        }
        TerminalDraftMenu.addDisconnect(to: menu, pairing: pairing)
    }

    @objc private func change(_ item: NSMenuItem) {
        guard let pairing, pairing.canAct,
            let choice = item.representedObject as? Change, choice.generation == pairing.generation,
            choice.destination.isCurrent, let pane = choice.destination.pane,
            window?.makeFirstResponder(pane.view) == true
        else { return }
        pairing.choose(choice.destination)
    }
}
