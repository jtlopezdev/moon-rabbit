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
            let source = controller.focusedCommandSession,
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
            let source = application.readingSource?.session,
            source.view === view, checkPresentation(activating), view.selectedRange() == selection,
            source.selectedReference()?.utf8.elementsEqual(token.utf8) == true
        else { return nil }
        return reader
    }

    func follow(in application: TerminalApplicationDelegate) -> Bool {
        guard let reader = current(in: application, activating: true), let view else {
            return false
        }
        return application.reveal(address, in: reader, from: view, at: selection)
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
    func follow(_ click: SharedReferenceClick, from view: NSTextView, at range: NSRange) -> Bool {
        let selected: String
        switch click {
        case .single(let token): selected = token
        case .pair(let token, let other):
            guard readers.resolve(other) != nil else { return declineClick(on: click.id, in: view) }
            selected = token
        case .incomplete(let id):
            return declineClick(on: id, in: view)
        }
        guard let (reader, address) = readers.resolve(selected) else {
            return declineClick(on: click.id, in: view)
        }
        return reveal(address, in: reader, from: view, at: range)
    }

    private func declineClick(on id: String, in view: NSTextView) -> Bool {
        guard let window = view.window as? TerminalWindow, let pane = window.citationOrigin,
            pane.view.window === window, !pane.session.isClosed, window.attachedSheet == nil,
            window.firstResponder === pane.view || window.firstResponder === view,
            readers.hasIssued(id)
        else { return false }
        window.makeFirstResponder(pane.view)
        let message =
            readers.resolve(id) == nil
            ? "The draft for this reference is closed."
            : "Select the complete reference to check it."
        announceTerminalStatus(in: window, message: message)
        return true
    }

    func reveal(
        _ address: SharedCitation, in reader: TerminalReading, from view: NSTextView,
        at range: NSRange
    ) -> Bool {
        guard readingSource?.session.view === view,
            let host = view.window as? TerminalWindow,
            let source = (host.windowController as? TerminalWindowController)?.activePane,
            source.view === view, reader.owner === readers,
            reader.revealCitation(address, keepingTop: reader.nearTop(of: view, at: range))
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
    fileprivate func nearTop(of view: NSTextView, at range: NSRange) -> Bool {
        guard let panel = sidebar?.panel, panel.mode == .collapsed, panel.terminal === view,
            let window = view.window
        else { return false }
        let screen = view.firstRect(forCharacterRange: range, actualRange: nil)
        let rect = view.convert(window.convertFromScreen(screen), from: nil)
        return DraftPaneLayout.keepTop(
            reference: rect, in: view.bounds.intersection(view.visibleRect))
    }

    @discardableResult
    func revealCitation(_ citation: SharedCitation, keepingTop: Bool = false) -> Bool {
        guard let host = hostWindow, host.canRevealTerminalTab else { return false }
        sidebar?.show(self, presentation: .check(keepingTop: keepingTop))
        if host.isMiniaturized { host.deminiaturize(nil) }
        host.revealTerminalTab()
        guard host.makeFirstResponder(textView) else { return false }
        textView.setSelectedRange(citation.range)
        sharing?.showReference(citation)
        let brief = sidebar?.panel?.mode == .checking ? citation.description.capitalized : nil
        reportSharingStatus(
            "Showing \(citation.description)", repeatAnnouncement: true, visible: brief)
        host.contentView?.layoutSubtreeIfNeeded()
        // TextKit can leave the viewport anywhere inside an oversized
        // selection. Reveal the range first, then require its start to be
        // visible too. Only the frozen reading scrolls.
        textView.scrollRangeToVisible(citation.range)
        textView.scrollRangeToVisible(NSRange(location: citation.range.location, length: 0))
        if sidebar?.panel?.mode == .checking, let sharing {
            textView.completeVisibleContext(sharing.excerpt.nearbyPassages(for: citation))
        }
        return true
    }
}

/// The source owns the checks and original selection coordinates. No window
/// or session should be kept alive by an excerpt.
@MainActor
struct TerminalSelectionEvidence {
    private let current: @MainActor () -> Bool
    private let restore: @MainActor () -> Bool

    init(current: @escaping @MainActor () -> Bool, restore: @escaping @MainActor () -> Bool) {
        self.current = current
        self.restore = restore
    }

    var isCurrent: Bool { current() }

    @discardableResult
    func reveal() -> Bool {
        // Changing a selection can synchronously run AppKit observers.
        isCurrent && restore() && isCurrent
    }
}
