// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// Only an explicitly paired recipient has a client. Preparation may record
/// a submission boundary, but must not read messages or results.
@MainActor
protocol EvidenceClient: AnyObject {
    var name: String { get }
    var isCurrent: Bool { get }
    func prepare(_ approved: Data) async throws -> EvidenceSubmission
}

/// Called only for the separate Return following an unchanged insertion.
/// The client captures its own predecessor and the approved bytes.
typealias EvidenceSubmission = @MainActor () async throws -> any EvidenceRecord

/// A candidate is not proof of a match. Only Check or explicit navigation
/// may ask the client to validate the submission and load this exact record.
@MainActor
protocol EvidenceRecord {
    func read() async throws -> EvidenceResult
}

/// The review is owned by one opted-in destination. A draft may compare
/// its earlier runs. A different selection never inherits those grants.
@MainActor
final class EvidenceReview {
    let client: any EvidenceClient
    private weak var recipient: TerminalDraftRecipient?
    private(set) var nextRun = 1
    private var receipts: [EvidenceReceipt] = []
    private var capture: Task<Void, Never>?
    private var pending: EvidenceReceipt?

    init(client: any EvidenceClient, recipient: TerminalDraftRecipient) {
        self.client = client
        self.recipient = recipient
    }

    var isCurrent: Bool {
        recipient?.evidence === self && recipient?.isCurrent == true && client.isCurrent
    }

    private var session: (any TerminalSharedInsertion)? {
        recipient?.pane?.session as? any TerminalSharedInsertion
    }

    func prepare(_ draft: SharedDraft) async throws -> EvidenceSubmission {
        try Task.checkCancellation()
        guard isCurrent, draft.run == nextRun else { throw EvidenceIssue.changed }
        guard pending == nil else { throw capture == nil ? EvidenceIssue.unsubmitted : .unfinished }
        guard receipts.count < 16 else { throw EvidenceIssue.full }
        guard draft.fitsForInsertion else { throw EvidenceIssue.limit }
        return try await client.prepare(Data(draft.prompt.utf8))
    }

    func record(
        _ draft: SharedDraft, for source: TerminalSelectionSharing,
        submission: @escaping EvidenceSubmission
    ) {
        guard isCurrent, draft.run == nextRun, let session else { return }
        let receipt = EvidenceReceipt(run: nextRun, source: source, clientName: client.name)
        nextRun += 1
        pending = receipt
        source.disclosure.refreshDestination()
        source.updateSizeWarning()
        session.afterDraft = { [weak self, weak receipt] submitted in
            guard let self, let receipt, pending === receipt else { return }
            guard submitted, isCurrent else { return endCapture() }
            observe(receipt, submission: submission)
        }
    }

    private func observe(_ receipt: EvidenceReceipt, submission: @escaping EvidenceSubmission) {
        session?.afterDraft = { [weak self] _ in self?.endCapture() }
        capture = Task { [weak self, weak receipt] in
            do {
                try Task.checkCancellation()
                guard self?.isCurrent == true else { throw EvidenceIssue.changed }
                let record = try await submission()
                try Task.checkCancellation()
                guard let self, let receipt, pending === receipt else { return }
                guard isCurrent else { return endCapture() }
                receipt.authorize(record)
                endCapture()
            } catch {
                if !Task.isCancelled { self?.endCapture() }
            }
        }
    }

    private func endCapture() {
        session?.afterDraft = nil
        capture?.cancel()
        capture = nil
        guard let receipt = pending else { return }
        pending = nil
        // Only a candidate turn occupies a retained slot. An edit or a
        // missed boundary must not evict the last checkable run for this draft.
        let previous = receipt.source.flatMap { last(for: $0) }
        if receipt.record != nil { receipts.append(receipt) }
        receipt.finish(previous: previous)
    }

    func last(for source: TerminalSelectionSharing) -> EvidenceReceipt? {
        if pending?.source === source { return pending }
        return receipts.last { $0.source === source }
    }

    func scope(through answer: EvidenceReceipt) -> [EvidenceReceipt] {
        guard isCurrent, let source = answer.source,
            let end = receipts.firstIndex(where: { $0 === answer })
        else { return [] }
        return receipts[...end].filter { $0.source === source }
    }

    func forget(_ source: TerminalSelectionSharing) {
        if pending?.source === source { endCapture() }
        if let visit = source.reader?.sidebar?.panel?.visit, visit.receipt.source === source {
            visit.done()
        }
        receipts.removeAll { receipt in
            guard receipt.source === source else { return false }
            receipt.retire()
            return true
        }
    }

    func retire() {
        endCapture()
        for receipt in receipts { receipt.retire() }
        receipts.removeAll()
        recipient = nil
    }

    deinit { capture?.cancel() }
}

@MainActor
final class EvidenceReceipt: NSObject {
    weak var source: TerminalSelectionSharing?
    weak var button: NSButton?
    let clientName: String
    private let run: Int
    var name: String { "Run \(run)" }
    private(set) var record: (any EvidenceRecord)?
    private(set) var frozen: EvidenceResult?
    private var finished = false

    init(run: Int, source: TerminalSelectionSharing, clientName: String) {
        self.clientName = clientName
        self.source = source
        self.run = run
    }

    func authorize(_ record: any EvidenceRecord) {
        self.record = record
    }

    func freeze(_ result: EvidenceResult) -> EvidenceResult? {
        guard record != nil else { return nil }
        if let frozen { return frozen == result ? frozen : nil }
        frozen = result
        return result
    }

    func finish(previous: EvidenceReceipt?) {
        finished = true
        guard let button else { return }
        if record == nil, let previous {
            self.button = nil
            previous.bind(button)
        } else {
            bind(button)
        }
    }

    func retire() {
        button?.isEnabled = false
        button = nil
        record = nil
        frozen = nil
        source = nil
    }

    func bind(_ button: NSButton) {
        self.button = button
        button.isEnabled = record != nil
        let earlier = record != nil && source?.lastQueued?.run != run
        button.title = earlier ? "Check " + name : "Check"
        let help = explanation(earlier: earlier)
        button.toolTip = help
        button.setAccessibilityLabel("Check " + name)
        button.setAccessibilityHelp(help)
    }

    private func explanation(earlier: Bool) -> String {
        if earlier {
            return "No matching submission for the last paste. Read \(name) in \(clientName)."
        }
        if record != nil { return "Read the reviewed turns for this draft in \(clientName)" }
        if finished { return "No matching submission. Use the \(clientName) transcript." }
        return "Submit the unchanged paste in \(clientName) first"
    }
}
