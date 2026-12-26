// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalApplicationDelegate {
    func addReadingCommands(to edit: NSMenu) {
        edit.addItem(.separator())
        edit.addItem(
            withTitle: "Keep Visible Text", action: #selector(keepVisibleText(_:)),
            keyEquivalent: "K"
        ).target = self
        edit.addItem(
            withTitle: "Keep Selection", action: #selector(keepSelection(_:)), keyEquivalent: ""
        ).target = self
        edit.addItem(
            withTitle: "Share Selection…", action: #selector(shareSelection(_:)), keyEquivalent: ""
        ).target = self
        edit.addItem(
            withTitle: "Ask About Selection…", action: #selector(askAboutSelection(_:)),
            keyEquivalent: "A"
        ).target = self
        addInsertionCommands(to: edit)
    }

    private func addInsertionCommands(to edit: NSMenu) {
        let insert = NSMenu(title: "Insert Shared Selection")
        insert.delegate = self
        edit.addItem(withTitle: insert.title, action: nil, keyEquivalent: "").submenu = insert
        edit.addItem(
            withTitle: "Reveal Evidence", action: #selector(revealEvidence(_:)), keyEquivalent: "R"
        ).target = self
        let focus = edit.addItem(
            withTitle: "Switch Between Terminal and Agent",
            action: #selector(switchSharingFocus(_:)),
            keyEquivalent: "a")
        focus.target = self
        focus.keyEquivalentModifierMask = [.option, .command]
        edit.addItem(.separator())
    }

    private var activeSharingSidebar: TerminalSharingSidebar? {
        guard isRunning, pendingClosePrompt == nil, copyActivity != nil,
            let window = windowSelection().key as? TerminalWindow,
            window.attachedSheet == nil, let sidebar = window.sharingSidebar
        else { return nil }
        return sidebar
    }

    @objc func switchSharingFocus(_ sender: NSMenuItem) {
        guard let sidebar = activeSharingSidebar else { return }
        if sidebar.focused == nil {
            sidebar.panel?.expand()
            sidebar.current?.sharing?.question.selectText(nil)
        } else {
            sidebar.returnToTerminal()
        }
    }

    func validateSharingCommand(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(shareSelection(_:)), #selector(askAboutSelection(_:)),
            #selector(revealEvidence(_:)):
            return readingSource?.session.selectionIsActive == true
        case #selector(insertSharedSelection(_:)):
            return canInsertShare(item)
        case #selector(switchSharingFocus(_:)): return activeSharingSidebar != nil
        default: return nil
        }
    }

    @objc func shareSelection(_ sender: NSMenuItem) { shareSelection(ask: false) }
    @objc func askAboutSelection(_ sender: NSMenuItem) { shareSelection(ask: true) }

    private func shareSelection(ask: Bool) {
        guard let activity = copyActivity, let source = readingSource,
            let pane = (source.window.windowController as? TerminalWindowController)?.activePane,
            pane.session === source.session
        else { return }
        let capture = source.session.captureReading(.selection, byteLimit: 1_048_576)
        guard case .retained(let text) = capture else {
            return explainReadingFailure(
                capture, scope: .selection, in: source.window, sharing: true)
        }
        let reader = makeSharedReading(text, pane: pane, activity: activity)
        readers.present(reader, beside: source.window as? TerminalWindow)
        if ask {
            reader.sharing?.question.selectText(nil)
        } else {
            reader.hostWindow?.makeFirstResponder(reader.textView)
        }
    }

    private func makeSharedReading(
        _ text: String, pane: TerminalPane, activity: TerminalCopyActivity
    )
        -> TerminalReading
    {
        let evidence = (pane.session as? any TerminalEvidenceSource)?.selectionEvidence()
        let sharing = TerminalSelectionSharing(
            excerpt: SharedExcerpt(id: nextShareID(), text: text),
            showSource: { [weak self, id = pane.notificationID] in
                self?.showOriginal(id, evidence: evidence) == true
            },
            copy: { [board = activity.pasteboard] prompt in
                board.clearContents()
                return board.setString(prompt, forType: .string)
            })
        return TerminalReading(
            .shared(sharing), log: activity.runtime, pasteboard: activity.pasteboard)
    }

    private func nextShareID() -> String {
        let open = Set(readers.drafts.compactMap { $0.sharing?.excerpt.id })
        var id: String
        repeat { id = "MR" + UUID().uuidString.prefix(8) } while open.contains(id)
        return id
    }

    private func showOriginal(_ id: UUID, evidence: TerminalSelectionEvidence?) -> Bool {
        guard isRunning, pendingClosePrompt == nil, let pane = terminalPane(id: id),
            !pane.session.isClosed, let window = pane.view.window, window.canRevealTerminalTab,
            let evidence, evidence.reveal()
        else { return false }
        focusPane(pane.view, in: window)
        return evidence.isCurrent
    }

    func connectEvidence(to controller: TerminalWindowController) {
        controller.draftPairing = TerminalDraftPairing(controller, application: self)
        controller.selectionMenuItems = selectionMenuItems
        controller.terminalWindow?.titlebar.enableSharing { [weak self] view in
            guard let self, readingSource?.session.view === view else { return }
            shareSelection(ask: true)
        }
        controller.onRevealCitation = { [weak self] view, token in
            guard let self, readingSource?.session.view === view else { return false }
            return revealCitation(token)
        }
    }

    private func revealCitation(_ citation: String) -> Bool {
        for reader in readers.drafts {
            if let range = reader.sharing?.excerpt.range(for: citation) {
                reader.revealCitation(citation, range: range)
                return true
            }
        }
        return false
    }

    @objc func revealEvidence(_ sender: NSMenuItem) {
        guard let source = readingSource else { return }
        if case .retained(let selected) = source.session.captureReading(.selection, byteLimit: 128),
            revealCitation(selected)
        {
            return
        }
        explainSharingFailure(
            "Couldn’t Reveal Evidence",
            "Select a reference such as MR7A31BFC0:2-4. Its Shared Selection window must still be open.",
            in: source.window)
    }

    func explainSharingFailure(_ title: String, _ reason: String, in window: NSWindow) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = reason
        alert.addButton(withTitle: "OK")
        alert.beginSheet(for: window, escapeResponse: .alertFirstButtonReturn) { _ in }
    }
}
