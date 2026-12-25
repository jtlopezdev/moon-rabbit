// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalApplicationDelegate {
    var selectionMenuItems: ((NSTextView) -> [NSMenuItem])? {
        guard copyActivity != nil else { return nil }
        return { [weak self] view in
            guard let self else { return [] }
            return TerminalSelectionMenu(self, for: view)?.items() ?? []
        }
    }
}

/// Menu items own their dispatch target. Keep only the original coordinates
/// and watch so that a stale action cannot use another pane's selection.
@MainActor
private final class TerminalSelectionMenu: NSObject, NSMenuItemValidation {
    private weak var application: TerminalApplicationDelegate?
    private weak var view: NSTextView?
    private weak var reference: TerminalReadingWindow?
    private let evidence: TerminalSelectionEvidence
    private let ranges: [NSValue]

    init?(_ application: TerminalApplicationDelegate, for view: NSTextView) {
        guard let session = application.readingSource?.session as? any TerminalEvidenceSource,
            session.view === view, let evidence = session.selectionEvidence()
        else { return nil }
        self.application = application
        self.view = view
        self.evidence = evidence
        ranges = view.selectedRanges
        let readers = application.readers.windows
        if !readers.isEmpty,
            case .retained(let token) = session.captureReading(.selection, byteLimit: 128)
        {
            reference = readers.first { $0.sharing?.excerpt.range(for: token) != nil }
        }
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
            view.selectedRanges == ranges, evidence.isCurrent
        else { return false }
        if item.action == #selector(reveal(_:)) {
            return application.readers.windows.contains { $0 === reference }
        }
        return true
    }

    @objc private func ask(_ sender: NSMenuItem) {
        if validateMenuItem(sender) { application?.askAboutSelection(sender) }
    }

    @objc private func share(_ sender: NSMenuItem) {
        if validateMenuItem(sender) { application?.shareSelection(sender) }
    }

    @objc private func reveal(_ sender: NSMenuItem) {
        if validateMenuItem(sender) { application?.revealEvidence(sender) }
    }
}
