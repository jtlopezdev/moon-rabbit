// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

// A viewport can project several disjoint passages onto one TextKit range,
// or two different history selections onto the very same highlight.
struct TerminalSelectionCoordinates: Equatable {
    let visible: [NSValue]
    let history: [TerminalSelectionSpan]

    var count: Int { history.isEmpty ? visible.count : history.count }
    var hasSelection: Bool {
        !history.isEmpty || visible.contains { $0.rangeValue.length > 0 }
    }
}

struct TerminalSelectionSpan: Equatable {
    let firstRow: Int
    let firstOffset: Int
    let lastRow: Int
    let lastOffset: Int
}

@MainActor
protocol TerminalHistorySelecting {
    var selectedPassages: [TerminalSelectionSpan] { get }
}

extension NSTextView {
    var selectionCoordinates: TerminalSelectionCoordinates {
        let history = (self as? any TerminalHistorySelecting)?.selectedPassages ?? []
        return TerminalSelectionCoordinates(visible: selectedRanges, history: history)
    }
}

/// Menu items own their dispatch target. Keep only the original coordinates
/// and watch so that a stale action cannot use another pane's selection.
@MainActor
final class TerminalSelectionMenu: NSObject, NSMenuItemValidation {
    private weak var application: TerminalApplicationDelegate?
    private weak var view: NSTextView?
    private let reference: TerminalCitation?
    private let evidence: TerminalSelectionEvidence
    private let selection: TerminalSelectionCoordinates

    init?(_ application: TerminalApplicationDelegate, for view: NSTextView) {
        guard let session = application.readingSource?.session,
            session.view === view, let evidence = session.selectionEvidence()
        else { return nil }
        self.application = application
        self.view = view
        self.evidence = evidence
        selection = view.selectionCoordinates
        reference = TerminalCitation(in: application, view: view)
    }

    func items() -> [NSMenuItem] {
        var items = [
            item("Ask About Selection…", #selector(ask(_:))),
            item("Share Selection…", #selector(share(_:))),
        ]
        if reference != nil { items.append(item("Reveal Evidence", #selector(reveal(_:)))) }
        return items
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.representedObject = self
        item.target = self
        return item
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let application, let view, application.readingSource?.session.view === view,
            view.selectionCoordinates == selection
        else { return false }
        if item.action == #selector(reveal(_:)) {
            // An established address can survive a spinner update. Capturing
            // fresh evidence still requires the original presentation.
            return reference?.current(in: application) != nil
        }
        return evidence.isCurrent
    }

    @objc private func ask(_ sender: NSMenuItem) {
        if validateMenuItem(sender) { application?.askAboutSelection(sender) }
    }

    @objc private func share(_ sender: NSMenuItem) {
        if validateMenuItem(sender) { application?.shareSelection(sender) }
    }

    @objc private func reveal(_ sender: NSMenuItem) {
        if let application { _ = reference?.follow(in: application) }
    }
}
