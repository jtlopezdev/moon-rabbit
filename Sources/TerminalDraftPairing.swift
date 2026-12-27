// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// A choice is specific to a pane and an observed job image. Holding it
/// cannot keep the pane, PTY, tab or application alive.
@MainActor
final class TerminalDraftRecipient {
    weak var pane: TerminalPane?
    let position: String
    fileprivate(set) var evidence: EvidenceReview?
    private let current: @MainActor () -> Bool

    init?(pane: TerminalPane, position: String) {
        guard let session = pane.session as? any TerminalSharedInsertion,
            let current = session.watchDraftJob()
        else { return nil }
        self.pane = pane
        self.position = position
        self.current = current
    }

    var isCurrent: Bool { pane != nil && current() }
}

/// Each tab owns its pairing. No draft can choose its own destination.
@MainActor
final class TerminalDraftPairing {
    weak var controller: TerminalWindowController?
    private(set) weak var application: TerminalApplicationDelegate?
    var launching: Task<Void, Never>?
    private(set) var recipient: TerminalDraftRecipient?
    private(set) var generation: UInt64 = 0

    init(_ controller: TerminalWindowController, application: TerminalApplicationDelegate) {
        self.controller = controller
        self.application = application
    }

    var canAct: Bool {
        guard let controller, let application, application.isRunning,
            application.pendingClosePrompt == nil, controller.canFocusOtherPane,
            let host = controller.terminalWindow, host.canPresentSheet,
            (host.tabGroup?.selectedWindow ?? host) === host
        else { return false }
        let selection = application.windowSelection()
        return selection.key === host && application.activeController(in: selection) === controller
    }

    func candidate() -> TerminalDraftRecipient? {
        guard canAct, let controller, controller.focusedCommandSession != nil,
            let direction = controller.terminalWindow?.splitDirection
        else { return nil }
        let pane = controller.activePane
        let label = direction.panePositionLabel(isPrimary: controller.terminalPanes.first === pane)
        return TerminalDraftRecipient(pane: pane, position: label)
    }

    func canChoose(_ choice: TerminalDraftRecipient) -> Bool {
        guard canAct, let controller, let pane = choice.pane,
            controller.focusedCommandSession === pane.session, choice.isCurrent
        else { return false }
        return pane !== recipient?.pane || recipient?.isCurrent != true
    }

    func choose(_ choice: TerminalDraftRecipient, evidence: (any EvidenceClient)? = nil) {
        guard canChoose(choice) else { return }
        if let evidence { choice.evidence = EvidenceReview(client: evidence, recipient: choice) }
        setRecipient(choice, message: "\(choice.position) selected for drafts.")
    }

    func checkExit(of pane: TerminalPane) {
        if pane === recipient?.pane && !pane.session.isRunning { refresh() }
    }

    func retire() {
        controller?.terminalWindow?.sharingSidebar?.panel?.endVisit()
        launching?.cancel()
        launching = nil
        recipient?.evidence?.retire()
        recipient = nil
        controller = nil
    }

    func refresh() {
        guard let recipient, !recipient.isCurrent else { return }
        setRecipient(nil, message: DraftInsertionIssue.disconnected.message)
    }

    func disconnect() {
        guard recipient != nil else { return }
        setRecipient(nil, message: "Drafts disconnected.")
    }

    private func setRecipient(_ choice: TerminalDraftRecipient?, message: String) {
        controller?.terminalWindow?.sharingSidebar?.panel?.visit?.done()
        launching?.cancel()
        launching = nil
        recipient?.evidence?.retire()
        recipient?.evidence = nil
        generation &+= 1
        recipient = choice
        guard let host = controller?.terminalWindow else { return }
        if let sidebar = host.sharingSidebar {
            sidebar.destinationChanged(message)
        } else if canAct {
            announceTerminalStatus(in: host, message: message)
        }
    }
}
