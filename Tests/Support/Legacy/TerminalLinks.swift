// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftTerm

@testable import MoonRabbit

@MainActor
final class TerminalLinks: TerminalLinkPresenter {
    private weak var terminal: SystemAppearanceTerminalView?
    private var dismissOnExit = false
    private let open: @MainActor (TerminalLinkRequest, URL) -> Void

    init(
        terminal: SystemAppearanceTerminalView,
        open: @escaping @MainActor (TerminalLinkRequest, URL) -> Void
    ) {
        self.terminal = terminal
        self.open = open
    }

    func presentDefaultAlert(_ request: TerminalLinkAlert) {
        guard let window = request.window, mayPresent(in: window) else { return }
        let alert = request.alert
        if let scroll = alert.accessoryView as? NSScrollView,
            let text = scroll.documentView as? NSTextView, !text.isEditable, text.delegate == nil
        {
            if text.accessibilityLabel() == nil { text.setAccessibilityLabel("Link destination") }
            text.delegate = self
        }
        let complete = request.complete
        dismissOnExit = false
        presentConsent(alert, in: window) {
            [weak self, weak window] response in
            guard let response, let window, self?.hasFocusedTerminal(in: window) == true else {
                return
            }
            complete(response)
        }
    }

    private func mayPresent(in window: NSWindow) -> Bool {
        hasFocusedTerminal(in: window) && window.attachedSheet == nil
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
        guard let window = terminal.window, mayPresent(in: window) else { return true }
        dismissOnExit = true
        guard case .file(let url, let displayPath) = candidate else {
            presentConsent(confirmation(for: nil), in: window) { _ in }
            return true
        }
        let alert = confirmation(for: url, displayPath: displayPath)
        presentConsent(alert, in: window) {
            [weak self, weak window] response in
            guard response == .alertSecondButtonReturn, let self, let window,
                let terminal = self.terminal, hasFocusedTerminal(in: window),
                terminal.unreportedRelativeFileCandidate(for: request, directory: directory)
                    == candidate
            else { return }
            open(request, url)
        }
        return true
    }

    func shellExited() {
        if dismissOnExit { dismissConsent() }
    }

    func deactivate() {
        terminal = nil
        dismissConsent()
    }
}
