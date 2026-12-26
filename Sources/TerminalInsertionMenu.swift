// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
protocol TerminalSharedInsertion: TerminalSession {
    /// Bind the menu action to the current recipient. Only an explicit user
    /// action may invoke the returned function. Success means input was admitted.
    func prepareSharedInsertion() -> (@MainActor (String) -> Bool)?
}

/// A menu may outlive both the draft and its intended foreground job.
@MainActor
private final class SharedInsertion {
    weak var reader: TerminalReadingWindow?
    weak var destination: (any TerminalSession)?
    let insert: @MainActor (String) -> Bool

    init(
        reader: TerminalReadingWindow, destination: any TerminalSession,
        insert: @escaping @MainActor (String) -> Bool
    ) {
        self.reader = reader
        self.destination = destination
        self.insert = insert
    }
}

extension TerminalApplicationDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let shares = readers.windows.reversed().filter { $0.sharing != nil }
        guard !shares.isEmpty else {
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
        for reader in shares {
            guard let sharing = reader.sharing else { continue }
            let item = menu.addItem(
                withTitle: sharing.menuLabel, action: #selector(insertSharedSelection(_:)),
                keyEquivalent: "")
            item.target = self
            item.representedObject = SharedInsertion(
                reader: reader, destination: destination, insert: insert)
        }
    }

    func canInsertShare(_ item: NSMenuItem) -> Bool {
        guard let request = item.representedObject as? SharedInsertion,
            let current = readingSource?.session, current === request.destination
        else { return false }
        return readers.windows.contains { $0 === request.reader }
    }

    @objc func insertSharedSelection(_ sender: NSMenuItem) {
        guard let source = readingSource,
            let request = sender.representedObject as? SharedInsertion,
            source.session === request.destination, let reader = request.reader,
            readers.windows.contains(where: { $0 === reader }), let sharing = reader.sharing
        else { return }
        guard request.insert(sharing.prompt) else {
            return explainSharingFailure(
                "Couldn’t Insert Shared Selection",
                "Check the agent pane and retry when input is idle. For large excerpts, use Copy for Agent.",
                in: source.window)
        }
        sharing.markAction("Paste queued")
        reader.reportSharingStatus("Review and submit in the receiving pane.")
    }
}
