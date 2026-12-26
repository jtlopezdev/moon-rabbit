// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
protocol TerminalSharedInsertion: TerminalSession {
    /// Observe just the next admitted action after a checked paste. Only
    /// report whether it was Return. The action itself stays with the PTY.
    var afterDraft: (@MainActor (Bool) -> Void)? { get set }

    /// A non-shell foreground generation, independent of individual keystrokes.
    func watchDraftJob() -> (@MainActor () -> Bool)?
    func draftIssue(for text: String) -> DraftInsertionIssue?

    /// Bind the menu action to the current recipient. Only an explicit user
    /// action may invoke the returned function. Success means input was admitted.
    func prepareSharedInsertion() -> (@MainActor (String) -> Bool)?
}

/// A menu may outlive both the draft and its intended foreground job.
@MainActor
private final class SharedInsertion {
    weak var reader: TerminalReading?
    weak var destination: (any TerminalSession)?
    let insert: @MainActor (String) -> Bool
    let draft: SharedDraft

    init(
        reader: TerminalReading, draft: SharedDraft, destination: any TerminalSession,
        insert: @escaping @MainActor (String) -> Bool
    ) {
        self.reader = reader
        self.draft = draft
        self.destination = destination
        self.insert = insert
    }
}

extension TerminalApplicationDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === NSApplication.shared.windowsMenu {
            return TerminalDraftMenu.update(menu, pairing: activeController?.draftPairing)
        }
        menu.removeAllItems()
        guard !readers.drafts.isEmpty else {
            menu.addItem(withTitle: "Share a selection first", action: nil, keyEquivalent: "")
            return
        }
        guard let destination = readingSource?.session as? any TerminalSharedInsertion,
            let insert = destination.prepareSharedInsertion()
        else {
            let title =
                readingSource?.session.isScrolledBack == true
                ? "Return to Live in the agent pane"
                : "Focus an agent that accepts bracketed paste"
            menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
            return
        }
        addShares(to: menu, destination: destination, insert: insert)
    }

    private func addShares(
        to menu: NSMenu, destination: any TerminalSharedInsertion,
        insert: @escaping @MainActor (String) -> Bool
    ) {
        for reader in readers.drafts.reversed() where reader.sidebar?.recipient == nil {
            guard let sharing = reader.sharing else { continue }
            sharing.invalidateInsertion()
            let draft = sharing.snapshot
            guard draft.fitsForInsertion, !sharing.disclosure.showingQueued else {
                let reason =
                    sharing.disclosure.showingQueued
                    ? "Show current first" : DraftInsertionIssue.tooLarge.message
                let label = "\(sharing.menuLabel) — \(reason)"
                menu.addItem(withTitle: label, action: nil, keyEquivalent: "")
                continue
            }
            let item = menu.addItem(
                withTitle: sharing.menuLabel, action: #selector(insertSharedSelection(_:)),
                keyEquivalent: "")
            item.target = self
            sharing.insertionItem = item
            item.representedObject = SharedInsertion(
                reader: reader, draft: draft, destination: destination, insert: insert)
        }
        if menu.items.isEmpty {
            menu.addItem(withTitle: "Review in the chosen pane", action: nil, keyEquivalent: "")
        }
    }

    func canInsertShare(_ item: NSMenuItem) -> Bool {
        guard let request = item.representedObject as? SharedInsertion,
            let current = readingSource?.session, current === request.destination
        else { return false }
        return request.reader?.owner === readers
            && request.reader?.sidebar?.recipient == nil
            && request.reader?.sharing?.matches(request.draft) == true
    }

    @objc func insertSharedSelection(_ sender: NSMenuItem) {
        guard let source = readingSource,
            let request = sender.representedObject as? SharedInsertion,
            source.session === request.destination, let reader = request.reader,
            reader.owner === readers, reader.sidebar?.recipient == nil,
            let sharing = reader.sharing, sharing.matches(request.draft)
        else { return }
        sharing.invalidateInsertion()
        guard request.insert(request.draft.prompt) else {
            return explainSharingFailure(
                "Couldn’t Insert Shared Selection",
                "Check the agent pane and retry when input is idle. For large excerpts, use Copy for Agent.",
                in: source.window)
        }
        sharing.recordQueued(request.draft, message: "Paste queued. Check the receiving pane.")
    }
}
