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
        if let visit = sidebar.panel?.visit { return visit.done() }
        if sidebar.focused == nil {
            if let panel = sidebar.panel, panel.focusCheck() { return }
            sidebar.panel?.expand()
            sidebar.current?.sharing?.question.selectText(nil)
        } else {
            sidebar.returnToTerminal()
        }
    }

    func validateSharingCommand(_ item: NSMenuItem) -> Bool? {
        switch item.action {
        case #selector(askAboutSelection(_:)):
            return keptQuestionSource != nil || checkedQuestionSource != nil
                || readingSource?.session.selectionIsActive == true
        case #selector(shareSelection(_:)), #selector(revealEvidence(_:)):
            return readingSource?.session.selectionIsActive == true
        case #selector(insertSharedSelection(_:)):
            return canInsertShare(item)
        case #selector(switchSharingFocus(_:)): return activeSharingSidebar != nil
        default: return nil
        }
    }

    @objc func shareSelection(_ sender: NSMenuItem) { shareSelection(ask: false) }
    @objc func askAboutSelection(_ sender: NSMenuItem) {
        if windowSelection().key is TerminalReadingWindow { return askFromKeptText() }
        if let visit = checkedQuestionSource { return askFromResult(visit) }
        shareSelection(ask: true)
    }

    private func shareSelection(ask: Bool) {
        guard let activity = copyActivity, let source = readingSource,
            let pane = (source.window.windowController as? TerminalWindowController)?.activePane,
            pane.session === source.session
        else { return }
        // Copy joins separate selections with a newline. Numbering that result
        // would make lines from different runs appear consecutive.
        if let view = source.session.view as? NSTextView, view.selectedRanges.count > 1 {
            return explainSeparatePassages(in: source.window)
        }
        let capture = source.session.captureReading(.selection, byteLimit: 1_048_576)
        guard case .retained(let text) = capture else {
            return explainReadingFailure(
                capture, scope: .selection, in: source.window, sharing: true)
        }
        let evidence = (pane.session as? any TerminalEvidenceSource)?.selectionEvidence()
        let reader = makeSharedReading(text, activity: activity) {
            [weak self, id = pane.notificationID] in
            self?.showOriginal(id, evidence: evidence) == true
        }
        readers.present(reader, beside: source.window as? TerminalWindow)
        if ask {
            reader.sharing?.question.selectText(nil)
        } else {
            reader.hostWindow?.makeFirstResponder(reader.textView)
        }
    }

    func makeSharedReading(
        _ text: String, activity: TerminalCopyActivity, sourceTitle: String = "Show in Terminal",
        showSource: @escaping () -> Bool
    ) -> TerminalReading {
        let sharing = TerminalSelectionSharing(
            excerpt: SharedExcerpt(id: readers.nextShareID(), text: text),
            theme: themePreference.selected, sourceTitle: sourceTitle, showSource: showSource,
            copy: { [board = activity.pasteboard] prompt in
                board.clearContents()
                return board.setString(prompt, forType: .string)
            })
        return TerminalReading(
            .shared(sharing), log: activity.runtime, pasteboard: activity.pasteboard)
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
        controller.terminalWindow?.titlebar.enableSharing(in: self)
        controller.onRevealCitation = { [weak self] view, click, range in
            self?.follow(click, from: view, at: range) == true
        }
    }

    @objc func revealEvidence(_ sender: NSMenuItem) {
        guard let source = readingSource else { return }
        if let view = source.session.view as? NSTextView,
            TerminalCitation(in: self, view: view)?.follow(in: self) == true
        {
            return
        }
        explainSharingFailure(
            "Couldn’t Reveal Evidence",
            "Select a reference such as MR7A31BFC0:2-4. Keep its draft open.",
            in: source.window)
    }

    func explainSeparatePassages(in window: NSWindow, keptGaps: Bool = false) {
        let advice =
            keptGaps
            ? "Keep one continuous passage before asking a question."
            : "Select one continuous passage for each draft."
        explainSharingFailure(
            "Select One Passage", advice + " To copy separate selections, use Copy.", in: window)
    }

    func explainSharingFailure(_ title: String, _ reason: String, in window: NSWindow) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = reason
        alert.addButton(withTitle: "OK")
        alert.beginSheet(for: window, escapeResponse: .alertFirstButtonReturn) { _ in }
    }
}
