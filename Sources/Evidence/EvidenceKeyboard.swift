// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox

/// With keyboard navigation off, AppKit skips push buttons when tabbing
/// from a popup. Keep just this small reader loop traversable.
@MainActor
func handleCheckKey(_ event: NSEvent, from view: NSView) -> Bool {
    guard let window = view.window as? TerminalWindow, window.firstResponder === view,
        let visit = window.sharingSidebar?.panel?.visit,
        event.modifierFlags.isDisjoint(with: [.command, .control, .option])
    else { return false }
    if event.keyCode == kVK_Escape {
        visit.done()
        return true
    }
    guard event.keyCode == kVK_Tab else { return false }
    let target = event.modifierFlags.contains(.shift) ? view.previousKeyView : view.nextKeyView
    guard let target, target.window === window else { return false }
    return window.makeFirstResponder(target)
}

final class EvidenceSourcePicker: NSPopUpButton {
    override var acceptsFirstResponder: Bool { isEnabled }

    override func keyDown(with event: NSEvent) {
        if !handleCheckKey(event, from: self) { super.keyDown(with: event) }
    }
}

final class EvidenceActionButton: DraftButton {
    override func keyDown(with event: NSEvent) {
        if !handleCheckKey(event, from: self) { super.keyDown(with: event) }
    }
}
