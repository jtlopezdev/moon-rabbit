// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm

@MainActor
final class TerminalFileLinks {
    private weak var terminal: SystemAppearanceTerminalView?
    private weak var sheet: NSWindow?
    private let open: @MainActor (TerminalLinkRequest, URL) -> Void

    init(
        terminal: SystemAppearanceTerminalView,
        open: @escaping @MainActor (TerminalLinkRequest, URL) -> Void
    ) {
        self.terminal = terminal
        self.open = open
    }

    func handle(
        _ request: TerminalLinkRequest, directory: @escaping @MainActor () -> String?
    ) -> Bool {
        guard let terminal else { return true }
        guard
            let candidate = terminal.unreportedRelativeFileCandidate(
                for: request, directory: directory)
        else { return false }
        guard let window = terminal.window, window.firstResponder === terminal,
            window.attachedSheet == nil
        else { return true }
        switch candidate {
        case .unavailable:
            let alert = NSAlert()
            alert.messageText = "Relative file unavailable"
            alert.informativeText =
                "Moon Rabbit couldn’t find an openable file in the local shell’s current folder."
            alert.addButton(withTitle: "OK")
            present(alert, in: window) { _ in }
        case .file(let url, let displayPath):
            confirm(request, url: url, displayPath: displayPath, in: window, directory: directory)
        }
        return true
    }

    private func confirm(
        _ request: TerminalLinkRequest, url: URL, displayPath: String, in window: NSWindow,
        directory: @escaping @MainActor () -> String?
    ) {
        let alert = NSAlert()
        alert.messageText = "Open this local file?"
        alert.informativeText = "Resolved using the shell’s current folder.\n\n\(displayPath)"
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
        alert.addButton(withTitle: "Open File").keyEquivalent = ""
        present(alert, in: window) { [weak self, weak window] response in
            guard response == .alertSecondButtonReturn,
                let self, let window, let terminal = self.terminal, terminal.window === window,
                window.firstResponder === terminal,
                terminal.unreportedRelativeFileCandidate(for: request, directory: directory)
                    == .file(url: url, displayPath: displayPath)
            else { return }
            self.open(request, url)
        }
    }

    private func present(
        _ alert: NSAlert, in window: NSWindow,
        reply: @escaping @MainActor (NSApplication.ModalResponse) -> Void
    ) {
        let sheet = alert.window
        self.sheet = sheet
        alert.beginSheetModal(for: window) { [weak self, weak sheet] response in
            guard let self, let sheet, self.sheet === sheet else { return }
            self.sheet = nil
            reply(response)
        }
    }

    func dismiss() {
        guard let sheet else { return }
        self.sheet = nil
        sheet.sheetParent?.endSheet(sheet, returnCode: .alertFirstButtonReturn)
    }

    func deactivate() {
        terminal = nil
        dismiss()
    }
}
