// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// NSTextView posts didChangeSelection when a selection finishes. Observe
/// only the focused view, never the terminal output or an in-progress drag.
@MainActor
final class TerminalAskButton: NSButton {
    private weak var terminal: NSTextView?
    private weak var application: TerminalApplicationDelegate?
    private var citation: TerminalCitation?
    private var pressing = false
    private var held: (view: NSTextView, selection: TerminalSelectionCoordinates)?

    init(_ application: TerminalApplicationDelegate) {
        self.application = application
        super.init(frame: .zero)
        font = .systemFont(ofSize: 12, weight: .medium)
        imagePosition = .imageLeading
        isBordered = false
        contentTintColor = application.themePreference.selected.actionColor
        isHidden = true
        target = self
        action = #selector(activateSelection)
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
        guard !pressing else { return }
        let selected = terminal?.selectionCoordinates.hasSelection == true
        guard selected, let terminal, let application else {
            citation = nil
            if !isHidden {
                isHidden = true
                superview?.needsLayout = true
            }
            return
        }
        citation = TerminalCitation(in: application, view: terminal)
        let label = citation.map { "Show \($0.address.description)" }
        let next = label ?? "Ask"
        guard isHidden || title != next else { return }
        title = next
        image =
            label == nil
            ? TerminalBadgePixels.ask.image()
            : NSImage(systemSymbolName: "text.magnifyingglass", accessibilityDescription: nil)
        setAccessibilityLabel(label ?? "Ask About Selection")
        toolTip =
            label.map { "\($0) in the saved selection (⇧⌘R). You can also ⌘-click a reference." }
            ?? "Ask about the selected text (⇧⌘A)"
        isHidden = false
        superview?.needsLayout = true
    }

    // AppKit may run a nested loop between press and release. Never change
    // the action under the pointer if the selection or reading disappears.
    override func mouseDown(with event: NSEvent) {
        guard !pressing, let terminal else { return }
        held = (terminal, terminal.selectionCoordinates)
        pressing = true
        super.mouseDown(with: event)
        pressing = false
        held = nil
        refresh()
    }

    override func accessibilityPerformPress() -> Bool {
        guard !pressing else { return false }
        pressing = true
        defer {
            pressing = false
            refresh()
        }
        return useSelection()
    }

    @objc private func activateSelection() { _ = useSelection() }

    private func useSelection() -> Bool {
        guard isEnabled, let terminal, !isHidden, let window, terminal.window === window,
            window.firstResponder === terminal, let application,
            application.readingSource?.session.view === terminal
                || application.checkedQuestionSource?.selectedView === terminal
        else { return false }
        if let held, held.view !== terminal || held.selection != terminal.selectionCoordinates {
            return false
        }
        guard let citation else {
            application.askAboutSelection(NSMenuItem())
            return true
        }
        guard citation.follow(in: application) else {
            announceTerminalStatus(in: window, message: "Reference unavailable. Select again.")
            return false
        }
        return true
    }
}
