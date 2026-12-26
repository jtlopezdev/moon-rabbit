// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Selection and reading lifetimes are independent. Keep the exact token,
/// the native coordinates and a watch on the original screen until dispatch.
@MainActor
struct TerminalCitation {
    private weak var reader: TerminalReading?
    private weak var view: NSTextView?
    private let evidence: TerminalSelectionEvidence?
    private let selection: NSRange
    private let token: String
    let address: SharedCitation

    init?(in application: TerminalApplicationDelegate, view: NSTextView) {
        guard !application.readers.drafts.isEmpty,
            let controller = view.window?.windowController as? TerminalWindowController,
            let source = controller.focusedCommandSession as? any TerminalEvidenceSource,
            source.view === view, let token = source.selectedReference(),
            let (reader, address) = application.readers.resolve(token)
        else { return nil }
        self.reader = reader
        self.view = view
        // During repaint a valid address must never silently turn into Ask.
        // An offer without a current revision can only explain its expiry.
        self.evidence = source.selectionEvidence()
        self.selection = view.selectedRange()
        self.token = token
        self.address = address
    }

    func current(in application: TerminalApplicationDelegate) -> TerminalReading? {
        guard let reader, reader.owner === application.readers, let view,
            let source = application.readingSource?.session as? any TerminalEvidenceSource,
            source.view === view, evidence?.isCurrent == true, view.selectedRange() == selection,
            source.selectedReference()?.utf8.elementsEqual(token.utf8) == true
        else { return nil }
        return reader
    }

    func follow(in application: TerminalApplicationDelegate) -> Bool {
        guard let reader = current(in: application), let view else { return false }
        return application.reveal(address, in: reader, from: view)
    }
}

extension TerminalReadingWindows {
    func resolve(_ selection: String) -> (TerminalReading, SharedCitation)? {
        let token = SharedCitation.proseToken(selection)
        guard token.hasPrefix("MR") else { return nil }
        for reader in drafts {
            if let address = reader.sharing?.excerpt.resolve(token) {
                return (reader, address)
            }
        }
        return nil
    }
}

extension TerminalApplicationDelegate {
    func reveal(_ address: SharedCitation, in reader: TerminalReading, from view: NSView) -> Bool {
        guard readingSource?.session.view === view,
            let pane = (view.window?.windowController as? TerminalWindowController)?.activePane,
            pane.view === view, reader.owner === readers, reader.revealCitation(address)
        else { return false }
        reader.textView.returnFromCitation = { [weak self, weak pane] in
            guard let self, isRunning, pendingClosePrompt == nil, let pane, !pane.session.isClosed,
                let window = pane.view.window, window.canRevealTerminalTab
            else { return false }
            focusPane(pane.view, in: window)
            return window.firstResponder === pane.view
        }
        return true
    }
}

extension TerminalReading {
    @discardableResult
    func revealCitation(_ citation: SharedCitation) -> Bool {
        guard let host = hostWindow, host.canRevealTerminalTab else { return false }
        sidebar?.show(self, checking: true)
        if host.isMiniaturized { host.deminiaturize(nil) }
        host.revealTerminalTab()
        guard host.makeFirstResponder(textView) else { return false }
        textView.setSelectedRange(citation.range)
        textView.scrollRangeToVisible(citation.range)
        sharing?.showReference(citation)
        reportSharingStatus("Showing \(citation.description)", repeatAnnouncement: true)
        return true
    }
}
