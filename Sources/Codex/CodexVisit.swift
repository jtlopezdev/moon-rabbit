// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// A transient visit in the existing draft reading. Cache only the turns
/// opened during this visit. The answering turn may have run no commands.
@MainActor
final class CodexVisit: NSObject {
    weak var panel: TerminalDraftPanel?
    private weak var origin: TerminalPane?
    private(set) weak var review: CodexReview?
    let receipt: CodexReceipt
    let grants: [CodexGrant]
    private(set) var results: [String: CodexResult] = [:]
    private(set) var quotes: [CodexQuote] = []
    private(set) var index = 0
    private var loading: Task<Void, Never>?
    var reader: TerminalReading?
    weak var sourcePicker: NSPopUpButton?
    var search = NSStackView()
    var displayed: CodexPassage?
    var choices: [CodexPassage] = []

    init?(panel: TerminalDraftPanel, receipt: CodexReceipt) {
        guard let review = panel.sidebar.recipient?.codex,
            let origin = panel.sidebar.pairing?.controller?.activePane,
            let grant = receipt.grant
        else { return nil }
        grants = review.scope(through: receipt)
        guard grants.last == grant else { return nil }
        self.panel = panel
        self.review = review
        self.origin = origin
        self.receipt = receipt
    }

    var isCurrent: Bool {
        guard let panel, panel.visit === self, panel.sidebar.pairing?.canAct == true,
            let review, review.isCurrent, receipt.source?.reader?.sidebar === panel.sidebar
        else { return false }
        return review.scope(through: receipt) == grants
    }

    var selection: String { receipt.source?.excerpt.text ?? "" }
    var hasNext: Bool { index + 1 < quotes.count }

    func begin() {
        guard let grant = grants.last else { return }
        load(grant) { visit, result in
            visit.quotes = CodexQuote.citations(
                in: result.answer, authorized: visit.grants.map(\.name),
                input: visit.receipt.source?.excerpt)
            visit.locate()
        }
    }

    private func load(
        _ grant: CodexGrant, then show: @escaping @MainActor (CodexVisit, CodexResult) -> Void
    ) {
        guard isCurrent, let review, grants.contains(grant) else { return }
        cancelRead()
        if let result = results[grant.turn] { return show(self, result) }
        message("Opening \(grant.name)…")
        loading = Task { [weak self, history = review.history, known = review.loaded] in
            do {
                let result = try await history.read(grant, allowing: known)
                try Task.checkCancellation()
                guard let self, isCurrent else { return }
                if let frozen = remember(result) { show(self, frozen) }
            } catch {
                self?.failed(error)
            }
        }
    }

    private func failed(_ error: Error) {
        guard !Task.isCancelled, isCurrent else { return }
        loading = nil
        message(((error as? CodexIssue) ?? .unavailable).message)
    }

    private func remember(_ result: CodexResult) -> CodexResult? {
        loading = nil
        guard let frozen = review?.freeze(result) else {
            message(CodexIssue.mismatch.message)
            return nil
        }
        results[result.grant.turn] = frozen
        return frozen
    }

    private func locate() {
        guard quotes.indices.contains(index) else {
            return message("No exact quote. Choose a source to read.")
        }
        let quote = quotes[index]
        let input = quote.inputRows(in: selection).map {
            CodexPassage(selection: selection, row: $0)
        }
        if quote.source == CodexQuote.selection { return reveal(input) }
        guard let grant = grants.first(where: { $0.name == quote.source }) else { return }
        load(grant) { visit, result in
            guard !result.executions.isEmpty || !input.isEmpty else {
                return visit.message("\(grant.name) recorded no commands. Choose a source to read.")
            }
            do {
                let matches = try result.matches(quote)
                visit.reveal(
                    input
                        + matches.map {
                            CodexPassage(result: result, command: $0.command, row: $0.row)
                        })
            } catch {
                visit.message(CodexIssue.limit.message)
            }
        }
    }

    private func reveal(_ matches: [CodexPassage]) {
        guard matches.count <= 16 else { return message(CodexIssue.limit.message) }
        if let only = matches.first, matches.count == 1 { return open(only) }
        if matches.isEmpty { return message("No matching line. Choose a source to read.") }
        message("More than one match. Choose a source.", choices: matches)
    }

    func browse(_ grant: CodexGrant) {
        load(grant) { visit, result in
            let commands = result.executions.map { CodexPassage(result: result, command: $0) }
            guard let first = commands.first else {
                return visit.message("\(grant.name) recorded no commands.")
            }
            if commands.count == 1 { return visit.open(first) }
            visit.message("Choose a command from \(grant.name).", choices: commands)
        }
    }

    func message(_ message: String, choices: [CodexPassage] = []) {
        displayed = nil
        self.choices = choices
        display(message, as: "Check")
    }

    func open(_ passage: CodexPassage) {
        guard isCurrent else { return }
        cancelRead()
        displayed = passage
        display(passage.output, as: passage.title)
    }

    @objc func next(_ sender: NSButton) {
        guard isCurrent, hasNext, let reader, sender.isDescendant(of: reader.view) else { return }
        // A missing or ambiguous quote in Your lines needs no new read.
        // The previous page must stop even when there is no request to replace it.
        cancelRead()
        index += 1
        choices = []
        locate()
    }

    deinit { loading?.cancel() }
}

extension CodexVisit {
    private func cancelRead() {
        loading?.cancel()
        loading = nil
    }

    func interruptRead() {
        if loading != nil { done() }
    }

    @objc func finish(_ sender: NSButton) {
        guard let reader, sender.isDescendant(of: reader.view) else { return }
        done()
    }

    func done() {
        guard let panel, panel.visit === self else { return }
        panel.finishCheck()
        _ = restoreFocus()
    }

    func restoreFocus() -> Bool {
        guard let origin, !origin.session.isClosed, let window = origin.view.window,
            panel?.window === window
        else { return false }
        return window.makeFirstResponder(origin.view)
    }

    func retire() {
        cancelRead()
        reader?.view.removeFromSuperview()
        reader = nil
        results = [:]
        displayed = nil
        choices = []
        quotes = []
    }

}
