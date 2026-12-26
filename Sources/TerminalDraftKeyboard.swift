// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox

/// Keep accessibility activation on the same target/action path as a click.
/// AppKit's default direct AX press can decline an unbordered button.
@MainActor
class DraftButton: NSButton {
    override var acceptsFirstResponder: Bool { isEnabled }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled, !isHiddenOrHasHiddenAncestor, window?.isVisible == true else {
            return false
        }
        performClick(nil)
        return true
    }
}

/// Only the focused button can consume Space. Never install a window key
/// equivalent that could capture typing intended for the receiving terminal.
@MainActor
final class DraftInsertButton: DraftButton {
    weak var panel: TerminalDraftPanel?

    override func keyDown(with event: NSEvent) {
        // Space can have started the review on another control. Require
        // a new press here before AppKit begins tracking the confirmation.
        if event.keyCode == kVK_Space && event.isARepeat { return }
        if event.charactersIgnoringModifiers == "\r" { return }
        if event.keyCode == kVK_Escape { return cancelOperation(nil) }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        guard let panel, panel.insertButton === self else { return }
        panel.expand()
        panel.sidebar.current?.sharing?.question.selectText(nil)
    }
}

extension TerminalDraftPanel {
    func focusForConfirmation(_ button: NSButton, reader: TerminalReading) {
        guard window?.makeFirstResponder(button) == true else { return cancelReview() }
        button.setAccessibilityHelp("Space inserts without Return. Escape returns to the question.")
        reader.reportSharingStatus("Space to insert. Escape to edit.")
    }
}

/// A docked control must not claim shortcuts addressed to a live pane.
final class SharingButton: DraftButton {
    private var currentDraft: TerminalSelectionSharing? {
        let docked = (window as? TerminalWindow)?.sharingSidebar?.focused
        return (docked ?? (window as? TerminalReadingWindow)?.reading)?.sharing
    }

    override func keyDown(with event: NSEvent) {
        if let draft = currentDraft,
            event.modifierFlags.isDisjoint(with: [.command, .control, .option])
        {
            if event.keyCode == kVK_Escape { return cancelOperation(nil) }
            if event.keyCode == kVK_Tab,
                draft.moveFocus(from: self, back: event.modifierFlags.contains(.shift))
            {
                return
            }
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        guard let reader = currentDraft?.reader else { return super.cancelOperation(sender) }
        reader.textView.cancelOperation(sender)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let sidebar = (window as? TerminalWindow)?.sharingSidebar, sidebar.focused == nil {
            return false
        }
        return super.performKeyEquivalent(with: event)
    }
}

extension TerminalSelectionSharing {
    // On the standard Mac keyboard setting Tab skips most native buttons.
    // Restrict this short sequence to a focused draft and its visible controls.
    func moveFocus(from current: NSButton? = nil, back: Bool = false) -> Bool {
        guard let reader, let window = reader.hostWindow else { return false }
        let controls = (actions.buttons + disclosure.buttons).filter {
            $0.window === window && !$0.isHiddenOrHasHiddenAncestor && $0.isEnabled
        }
        let index = current.flatMap { controls.firstIndex(of: $0) } ?? -1
        let next = index + (back ? -1 : 1)
        if controls.indices.contains(next) {
            let button = controls[next]
            guard window.makeFirstResponder(button) else { return false }
            button.scrollToVisible(button.bounds)
            return true
        }
        if back && !question.isHiddenOrHasHiddenAncestor {
            question.selectText(nil)
            return true
        }
        return window.makeFirstResponder(reader.textView)
    }
}
