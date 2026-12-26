// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Selection and reading lifetimes are independent. Keep the exact token,
/// the native coordinates and a watch on just that selection until dispatch.
@MainActor
struct TerminalCitation {
    private weak var reader: TerminalReading?
    private weak var view: NSTextView?
    private let checkPresentation: @MainActor (_ activating: Bool) -> Bool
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
        // Only a resolved, explicitly selected address can survive changes
        // elsewhere in the CLI. Restoring a source still requires its revision.
        self.checkPresentation = source.watchSelectedReference()
        self.selection = view.selectedRange()
        self.token = token
        self.address = address
    }

    func current(in application: TerminalApplicationDelegate, activating: Bool = false)
        -> TerminalReading?
    {
        guard let reader, reader.owner === application.readers, let view,
            let source = application.readingSource?.session as? any TerminalEvidenceSource,
            source.view === view, checkPresentation(activating), view.selectedRange() == selection,
            source.selectedReference()?.utf8.elementsEqual(token.utf8) == true
        else { return nil }
        return reader
    }

    func follow(in application: TerminalApplicationDelegate) -> Bool {
        guard let reader = current(in: application, activating: true), let view else {
            return false
        }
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
            let host = view.window as? TerminalWindow,
            let source = (host.windowController as? TerminalWindowController)?.activePane,
            source.view === view, reader.owner === readers, reader.revealCitation(address)
        else { return false }
        let pane = host.citationOrigin ?? source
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
        let brief = sidebar?.panel?.mode == .checking ? citation.description.capitalized : nil
        reportSharingStatus(
            "Showing \(citation.description)", repeatAnnouncement: true, visible: brief)
        return true
    }
}
