// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// The review is owned by one opted-in destination. A draft may compare
/// its earlier runs. A different selection never inherits those grants.
@MainActor
final class CodexReview {
    let history: CodexHistory
    private weak var recipient: TerminalDraftRecipient?
    private(set) var nextRun = 1
    private(set) var loaded: Set<String>
    private var receipts: [CodexReceipt] = []
    private var capture: Task<Void, Never>?
    private var pending: CodexReceipt?

    init(history: CodexHistory, recipient: TerminalDraftRecipient) {
        self.history = history
        self.recipient = recipient
        loaded = [history.binding.thread]
    }

    var isCurrent: Bool {
        recipient?.codex === self && recipient?.isCurrent == true
            && recipient?.pane?.codexServer?.running == true
    }

    private var session: (any TerminalSharedInsertion)? {
        recipient?.pane?.session as? any TerminalSharedInsertion
    }

    func prepare(_ draft: SharedDraft) async throws -> String? {
        guard isCurrent, draft.run == nextRun else { throw CodexIssue.changed }
        guard pending == nil else { throw capture == nil ? CodexIssue.unsubmitted : .unfinished }
        guard receipts.count < 16 else { throw CodexIssue.full }
        guard draft.fitsForInsertion else { throw CodexIssue.limit }
        return try await history.previous(allowing: loaded)
    }

    func record(_ draft: SharedDraft, for source: TerminalSelectionSharing, after prior: String?) {
        guard isCurrent, draft.run == nextRun, let session else { return }
        let receipt = CodexReceipt(run: nextRun, source: source)
        nextRun += 1
        pending = receipt
        source.disclosure.refreshDestination()
        source.updateSizeWarning()
        session.afterDraft = { [weak self, weak receipt] submitted in
            guard let self, let receipt, pending === receipt else { return }
            guard submitted, isCurrent else { return endCapture() }
            observe(receipt, approved: Data(draft.prompt.utf8), after: prior)
        }
    }

    private func observe(_ receipt: CodexReceipt, approved: Data, after prior: String?) {
        session?.afterDraft = { [weak self] _ in self?.endCapture() }
        capture = Task { [weak self, history, loaded, weak receipt] in
            do {
                let observed = try await history.following(prior, allowing: loaded)
                try Task.checkCancellation()
                guard let self, let receipt, pending === receipt else { return }
                guard isCurrent else { return endCapture() }
                self.loaded.formUnion(observed.loaded)
                receipt.authorize(
                    CodexGrant(
                        binding: history.binding, turn: observed.turn, name: receipt.name,
                        approved: approved))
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
        if receipt.grant != nil { receipts.append(receipt) }
        receipt.finish(previous: previous)
    }

    func last(for source: TerminalSelectionSharing) -> CodexReceipt? {
        if pending?.source === source { return pending }
        return receipts.last { $0.source === source }
    }

    func freeze(_ result: CodexResult) -> CodexResult? {
        guard isCurrent, let receipt = receipts.first(where: { $0.grant == result.grant })
        else { return nil }
        if let frozen = receipt.frozen { return frozen == result ? frozen : nil }
        receipt.frozen = result
        return result
    }

    func result(_ grant: CodexGrant) -> CodexResult? {
        receipts.first { $0.grant == grant }?.frozen
    }

    func scope(through answer: CodexReceipt) -> [CodexGrant] {
        guard isCurrent, let source = answer.source,
            let end = receipts.firstIndex(where: { $0 === answer })
        else { return [] }
        return receipts[...end].compactMap { $0.source === source ? $0.grant : nil }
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
final class CodexReceipt {
    weak var source: TerminalSelectionSharing?
    weak var button: NSButton?
    private let run: Int
    var name: String { "Run \(run)" }
    private(set) var grant: CodexGrant?
    var frozen: CodexResult?
    private var finished = false

    init(run: Int, source: TerminalSelectionSharing) {
        self.source = source
        self.run = run
    }

    func authorize(_ record: CodexGrant) {
        grant = record
    }

    func finish(previous: CodexReceipt?) {
        finished = true
        guard let button else { return }
        if grant == nil, let previous {
            self.button = nil
            previous.bind(button)
        } else {
            bind(button)
        }
    }

    func retire() {
        button?.isEnabled = false
        button = nil
        grant = nil
        frozen = nil
        source = nil
    }

    func bind(_ button: NSButton) {
        self.button = button
        button.isEnabled = grant != nil
        let earlier = grant != nil && source?.lastQueued?.run != run
        button.title = earlier ? "Check " + name : "Check"
        let help = explanation(earlier: earlier)
        button.toolTip = help
        button.setAccessibilityLabel("Check " + name)
        button.setAccessibilityHelp(help)
    }

    private func explanation(earlier: Bool) -> String {
        if earlier { return "No matching submission for the last paste. Read \(name) in Codex." }
        if grant != nil { return "Read the reviewed turns for this draft in Codex" }
        if finished { return "No matching submission. Use the Codex transcript." }
        return "Submit the unchanged paste in Codex first"
    }
}
