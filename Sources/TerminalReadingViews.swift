// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
final class KeptTextView: NSTextView {
    weak var reader: TerminalReading?
    var returnFromCitation: (() -> Bool)?

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned && reader?.sidebar?.panel?.mode != .checking { returnFromCitation = nil }
        return resigned
    }

    override func drawBackground(in rect: NSRect) {
        guard reader?.sharing != nil, let textLayoutManager else {
            return super.drawBackground(in: rect)
        }
        // Highlight the printed lines even when a short excerpt leaves space below.
        let height =
            textLayoutManager.usageBoundsForTextContainer.height + 2 * textContainerInset.height
        let block = NSRect(x: 0, y: 0, width: bounds.width, height: height)
        SharedSelectionStyle.highlight.setFill()
        NSBezierPath(roundedRect: block, xRadius: 6, yRadius: 6).fill()
    }

    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == "\t",
            event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]),
            reader?.sharing?.moveFocus() == true
        {
            return
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        let restore = returnFromCitation
        returnFromCitation = nil
        if let panel = reader?.sidebar?.panel, panel.mode == .checking { panel.collapse() }
        if restore?() == true { return }
        guard let sidebar = reader?.sidebar else { return super.cancelOperation(sender) }
        sidebar.returnToTerminal()
    }

    override func copy(_ sender: Any?) {
        reader?.copySelection()
    }

    override func performFindPanelAction(_ sender: Any?) {
        guard let item = sender as? NSMenuItem else { return }
        reader?.find(item)
    }
}

// Retain a literal query in this window, independent of the system Find panel.
final class KeptSearchCell: NSSearchFieldCell {
    private lazy var editor: NSTextView = {
        let editor = NSTextView()
        editor.isFieldEditor = true
        editor.enabledTextCheckingTypes = 0
        editor.usesFindPanel = false
        return editor
    }()

    override func fieldEditor(for controlView: NSView) -> NSTextView? { editor }
}
