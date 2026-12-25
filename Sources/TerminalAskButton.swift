// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Observe only the focused terminal. Selection changes affect visibility
/// without ever reading the text, constructing an excerpt or changing focus.
@MainActor
final class TerminalAskButton: NSButton {
    private weak var terminal: NSTextView?
    private let ask: (NSTextView) -> Void

    init(ask: @escaping (NSTextView) -> Void) {
        self.ask = ask
        super.init(frame: .zero)
        title = "Ask"
        font = .systemFont(ofSize: 12, weight: .medium)
        image = NSImage(systemSymbolName: "bubble.left", accessibilityDescription: nil)
        imagePosition = .imageLeading
        isBordered = false
        contentTintColor = SharedSelectionStyle.accent
        setAccessibilityLabel("Ask About Selection")
        toolTip = "Ask about the selected text (⇧⌘A)"
        isHidden = true
        target = self
        action = #selector(openQuestion)
    }

    required init?(coder: NSCoder) { nil }

    func track(_ view: NSTextView?) {
        guard terminal !== view else { return }
        let center = NotificationCenter.default
        center.removeObserver(
            self, name: NSTextView.didChangeSelectionNotification, object: terminal)
        terminal = view
        if let view {
            center.addObserver(
                self, selector: #selector(selectionChanged(_:)),
                name: NSTextView.didChangeSelectionNotification, object: view)
        }
        refresh()
    }

    @objc private func selectionChanged(_ notification: Notification) { refresh() }

    private func refresh() {
        let selected = terminal?.selectedRanges.contains { $0.rangeValue.length > 0 } == true
        guard isHidden == selected else { return }
        isHidden = !selected
        superview?.needsLayout = true
    }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled, !isHidden, terminal != nil, window?.firstResponder === terminal else {
            return false
        }
        performClick(nil)
        return true
    }

    @objc private func openQuestion() {
        guard let terminal, !isHidden, terminal.window === window,
            window?.firstResponder === terminal
        else { return }
        ask(terminal)
    }
}
