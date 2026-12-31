// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// The single-use action belongs to this visible review, not the tab's
/// longer-lived destination. The insertion itself also checks the live PTY.
@MainActor
struct TerminalDraftApproval {
    weak var reading: TerminalReading?
    weak var recipient: TerminalDraftRecipient?
    let draft: SharedDraft
    let insert: @MainActor (String) -> Bool
    var submission: EvidenceSubmission?

    func admit(to session: any TerminalSession) -> DraftInsertionIssue? {
        guard let recipient, recipient.isCurrent, recipient.evidence?.isCurrent != false
        else { return .disconnected }
        let prompt = draft.prompt
        if let issue = session.draftIssue(for: prompt) { return issue }
        return insert(prompt) ? nil : .busy
    }
}

extension TerminalDraftPanel {
    func review(in target: TerminalDraftRecipient, keyboard: Bool) {
        guard let reading = sidebar.current, let sharing = reading.sharing,
            !sharing.isComposing, !sharing.disclosure.showingQueued,
            sidebar.pairing?.canAct == true,
            let session = target.pane?.session
        else { return }
        let draft = sharing.snapshot
        if let issue = draft.sizeIssue { return reject(issue) }
        (window as? TerminalWindow)?.watchTabSelection()
        guard target.isCurrent else {
            sidebar.pairing?.refresh()
            return
        }
        // TerminalWindow exposes a compact recipient before assigning focus.
        session.withDraftFocus {
            guard window?.makeFirstResponder(session.view) == true else {
                return reject(.unfocused)
            }
            if let issue = session.draftIssue(for: draft.prompt) { return reject(issue) }
            offerInsertion(draft, in: reading, target: target, session: session, keyboard: keyboard)
        }
    }

    private func offerInsertion(
        _ draft: SharedDraft, in reader: TerminalReading, target: TerminalDraftRecipient,
        session: any TerminalSession, keyboard: Bool
    ) {
        guard let insert = session.prepareSharedInsertion(), sidebar.current === reader,
            sidebar.recipient === target, target.isCurrent, reader.sharing?.matches(draft) == true,
            sidebar.pairing?.canAct == true
        else { return reject(.unfocused) }
        let action = TerminalDraftApproval(
            reading: reader, recipient: target, draft: draft, insert: insert)
        guard let evidence = target.evidence else {
            return present(action, reader, target, keyboard)
        }
        prepare(action, in: evidence, keyboard: keyboard)
    }

    private func prepare(
        _ action: TerminalDraftApproval, in evidence: EvidenceReview, keyboard: Bool
    ) {
        action.reading?.reportSharingStatus("Checking destination…")
        preflight?.cancel()
        preflight = Task { [weak self] in
            do {
                var prepared = action
                prepared.submission = try await evidence.prepare(action.draft)
                try Task.checkCancellation()
                self?.prepared(prepared, in: evidence, keyboard: keyboard)
            } catch {
                if !Task.isCancelled {
                    self?.preflight = nil
                    action.reading?.reportSharingStatus(
                        ((error as? EvidenceIssue) ?? .unavailable).message(
                            for: evidence.client.name))
                }
            }
        }
    }

    private func prepared(
        _ action: TerminalDraftApproval, in evidence: EvidenceReview, keyboard: Bool
    ) {
        preflight = nil
        guard let reader = action.reading, let target = action.recipient, evidence.isCurrent,
            sidebar.current === reader, sidebar.recipient === target,
            reader.sharing?.matches(action.draft) == true, sidebar.pairing?.canAct == true,
            window?.firstResponder === target.pane?.view
        else { return }
        present(action, reader, target, keyboard)
    }

    private func present(
        _ action: TerminalDraftApproval, _ reader: TerminalReading,
        _ target: TerminalDraftRecipient,
        _ keyboard: Bool
    ) {
        preflight = nil
        let button = DraftInsertButton(
            title: "Insert Draft", target: self, action: #selector(confirm(_:)))
        button.toolTip = "Queue one bracketed paste without Return"
        button.controlSize = .small
        insertButton = button
        approval = action
        if expanded { reader.sharing?.actions.reviewing(in: self) }
        let title = keyboard && !expanded ? "\(target.position) · Space to insert" : target.position
        showBar(compactBar(barLabel(title), insert: button, keyboard: keyboard))
        button.panel = self
        if keyboard {
            focusForConfirmation(button, reader: reader)
        } else {
            reader.reportSharingStatus("Ready to insert. No text sent.")
        }
    }

    @objc private func confirm(_ sender: NSButton) {
        guard sender === insertButton, let action = approval else { return }
        approval = nil
        guard let target = action.recipient, target === sidebar.recipient,
            let session = target.pane?.session,
            let reading = action.reading, reading === sidebar.current, reading.owner != nil,
            let sharing = reading.sharing, sharing.matches(action.draft),
            sidebar.pairing?.canAct == true
        else { return reject(.unfocused) }
        // Keyboard navigation can put focus on this specific confirm button.
        let issue = session.withDraftFocus {
            if window?.firstResponder === sender { window?.makeFirstResponder(session.view) }
            return action.admit(to: session)
        }
        if let issue { return reject(issue) }
        sharing.recordQueued(
            action.draft,
            message: "Paste queued. Check and submit in \(target.position.lowercased()).",
            visible: "")
        if let submission = action.submission {
            target.evidence?.record(action.draft, for: sharing, submission: submission)
        }
        collapse(pasteQueued: true)
    }

    private func reject(_ issue: DraftInsertionIssue) {
        sidebar.pairing?.refresh()
        if expanded { updateDestination() } else { collapse(issue.shortMessage) }
        sidebar.current?.reportSharingStatus(issue.message)
    }
}
