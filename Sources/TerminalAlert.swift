// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

typealias TerminalAlertPresenter =
    @MainActor (
        NSAlert, NSWindow, NSApplication.ModalResponse,
        @escaping @MainActor (NSApplication.ModalResponse) -> Void
    ) -> Void

@MainActor
func presentTerminalAlert(
    _ alert: NSAlert, in owner: NSWindow, escapeResponse: NSApplication.ModalResponse,
    completion: @escaping @MainActor (NSApplication.ModalResponse) -> Void
) {
    alert.beginSheet(for: owner, escapeResponse: escapeResponse, completion: completion)
}

extension NSAlert {
    @MainActor
    func present(in owner: NSWindow?) {
        if let owner, owner.isVisible {
            beginSheetModal(for: owner, completionHandler: nil)
        } else {
            // Establish the alert as the focus target before entering AppKit’s modal loop.
            window.makeKeyAndOrderFront(nil)
            _ = runModal()
        }
    }

    // Making Cancel the Return default replaces AppKit's native Escape shortcut.
    @MainActor
    func beginSheet(
        for owner: NSWindow, escapeResponse: NSApplication.ModalResponse,
        completion: @escaping @MainActor (NSApplication.ModalResponse) -> Void
    ) {
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) {
            [weak sheet = window] event in
            guard let sheet, event.window === sheet, let parent = sheet.sheetParent,
                event.charactersIgnoringModifiers == "\u{1B}",
                event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift])
            else { return event }
            parent.endSheet(sheet, returnCode: escapeResponse)
            return nil
        }
        beginSheetModal(for: owner) { response in
            if let monitor { NSEvent.removeMonitor(monitor) }
            completion(response)
        }
    }
}
