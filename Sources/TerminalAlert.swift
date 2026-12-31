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
    convenience init(_ title: String, detail: String) {
        self.init()
        messageText = title
        informativeText = detail
    }

    @MainActor
    static func explain(_ title: String, _ reason: String, in window: NSWindow) {
        let alert = NSAlert(title, detail: reason)
        alert.addButton(withTitle: "OK")
        alert.beginSheet(for: window, escapeResponse: .alertFirstButtonReturn) { _ in }
    }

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

/// A terminal owns each prompt only while it can still act on the response.
/// Retire the sheet before ending it. A completion can arrive after a new request.
@MainActor
class TerminalConsent: NSObject {
    private weak var sheet: NSWindow?
    private var cancel = NSApplication.ModalResponse.alertFirstButtonReturn

    var hasPendingConsent: Bool { sheet != nil }

    func dismissConsent() {
        guard let sheet else { return }
        self.sheet = nil
        sheet.sheetParent?.endSheet(sheet, returnCode: cancel)
    }

    func presentConsent(
        _ alert: NSAlert, in window: NSWindow,
        cancel: NSApplication.ModalResponse = .alertFirstButtonReturn,
        using present: TerminalAlertPresenter = presentTerminalAlert,
        reply: @escaping @MainActor (NSApplication.ModalResponse?) -> Void
    ) {
        let sheet = alert.window
        self.sheet = sheet
        self.cancel = cancel
        present(alert, window, cancel) { [weak self, weak sheet] response in
            guard let self, let sheet, self.sheet === sheet else { return reply(nil) }
            self.sheet = nil
            reply(response)
        }
    }

    func requestClipboard(
        _ message: String, button: String, in window: NSWindow,
        using present: TerminalAlertPresenter = presentTerminalAlert,
        reply: @escaping @MainActor (Bool) -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: button).keyEquivalent = ""
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
        presentConsent(alert, in: window, cancel: .alertSecondButtonReturn, using: present) {
            reply($0 == .alertFirstButtonReturn)
        }
    }
}
