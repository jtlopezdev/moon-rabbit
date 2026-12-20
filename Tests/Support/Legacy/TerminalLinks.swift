// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm

@testable import MoonRabbit

@MainActor
final class TerminalLinks: NSObject {
    private enum AlertLifetime {
        case shell
        case pane
    }

    private struct Presentation {
        weak var sheet: NSWindow?
        let lifetime: AlertLifetime
    }

    private weak var terminal: SystemAppearanceTerminalView?
    private var presentation: Presentation?
    private let open: @MainActor (TerminalLinkRequest, URL) -> Void

    init(
        terminal: SystemAppearanceTerminalView,
        open: @escaping @MainActor (TerminalLinkRequest, URL) -> Void
    ) {
        self.terminal = terminal
        self.open = open
    }

    func presentDefaultAlert(_ request: TerminalLinkAlert) {
        guard let window = request.window, hasFocusedTerminal(in: window),
            window.attachedSheet == nil
        else {
            return
        }
        let complete = request.complete
        present(request.alert, in: window, lifetime: .pane) { [weak self, weak window] response in
            guard let window, self?.hasFocusedTerminal(in: window) == true else { return }
            complete(response)
        }
    }

    private func hasFocusedTerminal(in window: NSWindow) -> Bool {
        guard let terminal else { return false }
        return terminal.window === window && window.firstResponder === terminal
    }

    func handle(
        _ request: TerminalLinkRequest, directory: @escaping @MainActor () -> String?
    ) -> Bool {
        guard let terminal else { return true }
        guard
            let candidate = terminal.unreportedRelativeFileCandidate(
                for: request, directory: directory)
        else { return false }
        guard let window = terminal.window, hasFocusedTerminal(in: window),
            window.attachedSheet == nil
        else { return true }
        switch candidate {
        case .unavailable:
            let alert = NSAlert()
            alert.messageText = "Relative file unavailable"
            alert.informativeText =
                "Moon Rabbit couldn’t find an openable file in the local shell’s current folder."
            alert.addButton(withTitle: "OK")
            present(alert, in: window, lifetime: .shell) { _ in }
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
        alert.informativeText = "Resolved using the shell’s current folder."
        alert.accessoryView = destinationView(displayPath)
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
        alert.addButton(withTitle: "Open File").keyEquivalent = ""
        present(alert, in: window, lifetime: .shell) { [weak self, weak window] response in
            guard response == .alertSecondButtonReturn,
                let self, let window, let terminal = self.terminal, terminal.window === window,
                window.firstResponder === terminal,
                terminal.unreportedRelativeFileCandidate(for: request, directory: directory)
                    == .file(url: url, displayPath: displayPath)
            else { return }
            self.open(request, url)
        }
    }

    private func destinationView(_ path: String) -> NSView {
        let limit = NSSize(width: 280, height: 192)
        let label = TerminalTextLabel.wrapping(path)
        label.lineBreakMode = .byCharWrapping
        label.preferredMaxLayoutWidth = limit.width
        label.setFrameSize(label.intrinsicContentSize)
        guard label.frame.height > limit.height else { return label }

        // Keep the buttons on screen even for paths expanded by escaping control characters.
        let scroll = NSTextView.scrollableTextView()
        scroll.setFrameSize(limit)
        guard let text = scroll.documentView as? NSTextView else { return label }
        text.isEditable = false
        text.isRichText = false
        text.font = label.font
        text.setAccessibilityLabel("File path")
        text.string = path
        return scroll
    }

    private func present(
        _ alert: NSAlert, in window: NSWindow, lifetime: AlertLifetime,
        reply: @escaping @MainActor (NSApplication.ModalResponse) -> Void
    ) {
        if let scroll = alert.accessoryView as? NSScrollView,
            let text = scroll.documentView as? NSTextView, !text.isEditable, text.delegate == nil
        {
            if text.accessibilityLabel() == nil { text.setAccessibilityLabel("Link destination") }
            text.delegate = self
        }
        let sheet = alert.window
        presentation = Presentation(sheet: sheet, lifetime: lifetime)
        alert.beginSheet(for: window, escapeResponse: .alertFirstButtonReturn) {
            [weak self, weak sheet] response in
            guard let self, let sheet, self.presentation?.sheet === sheet else { return }
            self.presentation = nil
            reply(response)
        }
    }

    func shellExited() {
        guard presentation?.lifetime == .shell else { return }
        dismiss()
    }

    private func dismiss() {
        let sheet = presentation?.sheet
        presentation = nil
        if let sheet { sheet.sheetParent?.endSheet(sheet, returnCode: .alertFirstButtonReturn) }
    }

    func deactivate() {
        terminal = nil
        dismiss()
    }
}

extension TerminalLinks: NSTextViewDelegate {
    // The read-only destination otherwise consumes Return as a newline.
    func textView(_ textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(NSResponder.insertNewline(_:)),
            let button = textView.window?.defaultButtonCell
        else { return false }
        button.performClick(textView)
        return true
    }
}
