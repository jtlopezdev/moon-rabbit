// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// The Window menu installs this command. A tracked item
/// captures the original tab, even while the permission sheet is pending.
@MainActor
final class CodexPairCommand: NSObject, NSMenuItemValidation {
    static let title = "Pair with Codex…"
    private weak var pairing: TerminalDraftPairing?
    private let generation: UInt64

    init(_ pairing: TerminalDraftPairing) {
        self.pairing = pairing
        generation = pairing.generation
    }

    static func update(_ menu: NSMenu, pairing: TerminalDraftPairing?) {
        guard let item = menu.item(withTitle: title) else { return }
        let command = pairing.map(CodexPairCommand.init)
        item.representedObject = command
        item.target = command
        item.action = command == nil ? nil : #selector(offer(_:))
        item.isHidden = pairing?.controller?.terminalPanes.count == 2
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        canStart && pairing?.launching == nil
    }

    private var canStart: Bool {
        guard let pairing, pairing.generation == generation,
            let application = pairing.application, application.isRunning,
            application.copyActivity != nil, application.pendingClosePrompt == nil,
            let controller = pairing.controller, controller.canSplit,
            let host = controller.terminalWindow, host.canPresentSheet
        else { return false }
        let selection = application.windowSelection()
        return selection.key === host && application.activeController(in: selection) === controller
            && (host.tabGroup?.selectedWindow ?? host) === host
    }

    @objc private func offer(_ sender: NSMenuItem) {
        guard validateMenuItem(sender), let controller = pairing?.controller,
            let host = controller.terminalWindow
        else { return }
        guard let directory = controller.directoryForNewShell() else {
            return failure("Can’t confirm the shell folder. Try a fresh shell.")
        }
        guard let installation = pairing?.application?.codexInstallation() else {
            return failure("Can’t find the Codex CLI. You can still copy a draft.")
        }
        let sheet = NSAlert()
        sheet.messageText = "Open a new Codex pane in this folder?"
        sheet.informativeText = disclosure(directory)
        sheet.addButton(withTitle: "Open and Pair")
        sheet.addButton(withTitle: "Cancel")
        sheet.beginSheetModal(for: host) { [self] response in
            if response == .alertFirstButtonReturn { start(installation, directory: directory) }
        }
    }

    private func disclosure(_ directory: String) -> String {
        """
        \(directory)

        Codex uses your account, history and tools. It starts in read-only mode. You decide what to paste and press Return in Codex.

        Moon Rabbit checks turn IDs at review and submission. Check can read a whole turn before confirming it matches this draft, including replies, commands and other output (up to 128 KiB per turn). Disconnect Drafts ends access.
        """
    }

    private func start(_ installation: CodexInstallation, directory: String) {
        guard let pairing, pairing.launching == nil else { return }
        // The sheet is still attached while AppKit delivers its response.
        // Check the key tab and requested directory after dismissal.
        pairing.launching = Task { [self] in
            defer { if !Task.isCancelled { self.pairing?.launching = nil } }
            guard !Task.isCancelled, canStart,
                self.pairing?.controller?.directoryForNewShell() == directory
            else { return }
            do {
                let server = try CodexServer(installation, directory: directory)
                self.pairing?.controller?.onChildTermination?(server.reaped)
                try await server.waitUntilReady()
                try await connect(server, installation)
            } catch {
                if !Task.isCancelled { failure("Couldn’t pair Codex. You can still copy a draft.") }
            }
        }
    }

    private func connect(_ server: CodexServer, _ installation: CodexInstallation) async throws {
        try Task.checkCancellation()
        guard canStart, let pairing, let controller = pairing.controller,
            let application = pairing.application,
            controller.directoryForNewShell() == server.directory
        else { return }
        let plan = installation.client(directory: server.directory, server: server.endpoint)
        application.openCodex(in: controller, plan: plan)
        let pane = controller.activePane
        guard controller.terminalPanes.count == 2, controller.terminalPanes.last === pane,
            pane.session.isRunning
        else { throw EvidenceIssue.unavailable }
        pane.codexServer = server
        let history = try await server.pinFreshThread()
        try Task.checkCancellation()
        guard generation == pairing.generation, server.running, pane.codexServer === server,
            let choice = pairing.candidate(), choice.pane === pane
        else { throw EvidenceIssue.changed }
        let client = CodexEvidence(history: history, pane: pane, server: server)
        pairing.choose(choice, evidence: client)
    }

    private func failure(_ message: String) {
        guard let host = pairing?.controller?.terminalWindow, host.canPresentSheet,
            pairing?.application?.windowSelection().key === host
        else { return }
        let sheet = NSAlert()
        sheet.messageText = message
        sheet.beginSheetModal(for: host)
    }
}
