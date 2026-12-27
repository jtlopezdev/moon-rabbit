// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalDraftPanel {
    typealias Style = SharedSelectionStyle

    func applyStyle(_ style: Style) {
        self.style = style
        backgroundColor = style.panel
        bar?.fillColor = style.paper
        barTitle?.textColor = style.ink
        insertSurface?.fillColor = style.insert
        visit?.reader?.applyStyle(style)
    }

    func editorBar() -> NSBox {
        var items = sidebar.headerControls()
        let hide = button("Show Terminal", #selector(showTerminal))
        hide.toolTip = "Return to the receiving pane without sending the draft"
        items.append(hide)
        return surface(items)
    }

    var collapsedTitle: String {
        guard let recipient = sidebar.recipient else { return "Disconnected" }
        if checkedPaste != nil, let run = sidebar.current?.sharing?.lastQueued?.run {
            return "Run \(run)"
        }
        if sidebar.hasMultipleReadings, let draft = sidebar.current?.sharing {
            let hint = draft.excerpt.draftHint(question: draft.question.stringValue)
            return "Draft · \(hint)"
        }
        return sidebar.current?.sharing?.lastQueued == nil ? recipient.position : ""
    }

    func compactBar(_ title: NSTextField, insert: NSButton? = nil, keyboard: Bool = false) -> NSBox
    {
        let show = button("Show Draft", #selector(showDraft))
        show.toolTip = "Reopen the current draft"
        var items: [NSView] = [title, NSView()]
        if !expanded && !keyboard {
            if insert == nil, sidebar.current?.sharing?.lastQueued != nil {
                if let receipt = checkedPaste { items.append(checkButton(receipt)) }
                items.append(receiptButton())
            }
            items.append(show)
        }
        if let insert {
            insert.isBordered = false
            insert.attributedTitle = NSAttributedString(
                string: insert.title,
                attributes: [
                    .foregroundColor: style.buttonText,
                    .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
                ])
            let primary = Style.surface(style.insert, containing: insert, radius: 5)
            insertSurface = primary
            primary.widthAnchor.constraint(equalToConstant: 112).isActive = true
            primary.heightAnchor.constraint(equalToConstant: 28).isActive = true
            items.append(primary)
        }
        return surface(items)
    }

    private func receiptButton() -> NSButton {
        let receipt = button("Last paste", #selector(inspectLastQueued(_:)))
        let help = SharedPromptPreview.lastPasteHelp
        receipt.setAccessibilityHelp(help)
        receipt.toolTip = help
        return receipt
    }

    private func surface(_ items: [NSView]) -> NSBox {
        let row = Style.row(items, height: DraftPaneLayout.bar)
        row.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        return Style.surface(style.paper, containing: row)
    }

    func barLabel(_ title: String) -> NSTextField {
        let field = Style.label(title, size: 13, color: style.ink, weight: .semibold)
        barTitle = field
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
        guard let window, let pairing, pairing.canAct, let draft = current?.sharing,
            !draft.isComposing,
            let choice = item.representedObject as? Change, choice.generation == pairing.generation,
            choice.destination.isCurrent, let pane = choice.destination.pane
        else { return }
        // The destination needs focus for validation. A remount detaches the
        // field editor, so save its range before moving through the terminal.
        let restore = draft.focusAfterPairing(in: window)
        guard window.makeFirstResponder(pane.view) else { return }
        pairing.choose(choice.destination)
        guard pairing.recipient === choice.destination, pairing.canAct,
            draft.reader?.sidebar?.current?.sharing === draft
        else { return }
        restore()
    }
}

extension TerminalSelectionSharing {
    fileprivate func focusAfterPairing(in window: NSWindow) -> () -> Void {
        guard let editor = question.currentEditor(), window.firstResponder === editor else {
            let prior = window.firstResponder as? NSView
            return {
                guard let prior, prior.window === window, !prior.isHiddenOrHasHiddenAncestor else {
                    return
                }
                window.makeFirstResponder(prior)
            }
        }
        let selection = editor.selectedRange
        let value = editor.string
        return { [question] in
            guard question.window === window, !question.isHiddenOrHasHiddenAncestor,
                question.stringValue.utf8.elementsEqual(value.utf8),
                window.makeFirstResponder(question)
            else { return }
            question.currentEditor()?.selectedRange = selection
        }
    }
}

extension TerminalDraftPanel {
    @objc func showTerminal() {
        guard let terminal, let window else { return }
        collapse()
        window.makeFirstResponder(terminal)
    }

    @objc func showDraft() {
        guard let reader = sidebar.current else { return }
        expand()
        window?.makeFirstResponder(reader.textView)
        reader.textView.scrollRangeToVisible(reader.textView.selectedRange())
    }

}
