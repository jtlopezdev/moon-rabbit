// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// A transient visit in the existing draft reading. Cache only the runs
/// opened during this visit. The answer may refer to earlier runs only.
@MainActor
final class EvidenceVisit: NSObject {
    weak var panel: TerminalDraftPanel?
    private weak var origin: TerminalPane?
    private weak var review: EvidenceReview?
    let receipt: EvidenceReceipt
    let scope: [EvidenceReceipt]
    private(set) var results: [EvidenceReceipt: EvidenceResult] = [:]
    private(set) var quotes: [EvidenceQuote] = []
    private(set) var index = 0
    private var loading: Task<Void, Never>?
    var reader: TerminalReading?
    weak var sourcePicker: NSPopUpButton?
    var search = NSStackView()
    var displayed: EvidencePassage?
    var choices: [EvidencePassage] = []

    init?(panel: TerminalDraftPanel, receipt: EvidenceReceipt) {
        guard let review = panel.sidebar.recipient?.evidence,
            let origin = panel.sidebar.pairing?.controller?.activePane,
            receipt.record != nil
        else { return nil }
        scope = review.scope(through: receipt)
        guard scope.last === receipt else { return nil }
        self.panel = panel
        self.review = review
        self.origin = origin
        self.receipt = receipt
    }

    var isCurrent: Bool {
        guard let panel, panel.visit === self, panel.sidebar.pairing?.canAct == true,
            let review, review.isCurrent, receipt.source?.reader?.sidebar === panel.sidebar
        else { return false }
        return review.scope(through: receipt) == scope
    }

    var selection: String { receipt.source?.excerpt.text ?? "" }
    var hasNext: Bool { index + 1 < quotes.count }

    func begin() {
        load(receipt) { visit, result in
            visit.quotes = EvidenceQuote.citations(
                in: result.answer, authorized: visit.scope.map(\.name),
                input: visit.receipt.source?.excerpt)
            visit.locate()
        }
    }

    private func load(
        _ run: EvidenceReceipt,
        then show: @escaping @MainActor (EvidenceVisit, EvidenceResult) -> Void
    ) {
        guard isCurrent, scope.contains(run), let record = run.record else { return }
        cancelRead()
        if let result = results[run] { return show(self, result) }
        message("Opening \(run.name)…")
        loading = Task { [weak self] in
            do {
                try Task.checkCancellation()
                guard self?.isCurrent == true else { return }
                let result = try await record.read()
                try Task.checkCancellation()
                guard let self, isCurrent, let frozen = remember(result, for: run) else { return }
                show(self, frozen)
            } catch {
                self?.failed(error)
            }
        }
    }

    private func failed(_ error: Error) {
        guard !Task.isCancelled, isCurrent else { return }
        loading = nil
        message(((error as? EvidenceIssue) ?? .unavailable).message(for: receipt.clientName))
    }

    private func remember(_ result: EvidenceResult, for run: EvidenceReceipt) -> EvidenceResult? {
        loading = nil
        guard let frozen = run.freeze(result) else {
            message(EvidenceIssue.mismatch.message(for: receipt.clientName))
            return nil
        }
        results[run] = frozen
        return frozen
    }

    private func locate() {
        guard quotes.indices.contains(index) else {
            return message("No exact quote. Choose a source to read.")
        }
        let quote = quotes[index]
        let input = quote.inputRows(in: selection).map {
            EvidencePassage(selection: selection, row: $0)
        }
        if quote.source == EvidenceQuote.selection { return reveal(input) }
        guard let run = scope.first(where: { $0.name == quote.source }) else { return }
        load(run) { visit, result in
            guard !result.sources.isEmpty || !input.isEmpty else {
                return visit.message(
                    "\(run.name) has no recorded sources. Choose a source to read.")
            }
            do {
                let matches = try result.matches(quote, in: run.name)
                let passages = matches.map {
                    EvidencePassage(run: run, result: result, source: $0.source, row: $0.row)
                }
                visit.reveal(input + passages)
            } catch {
                visit.message(EvidenceIssue.limit.message(for: visit.receipt.clientName))
            }
        }
    }

    private func reveal(_ matches: [EvidencePassage]) {
        guard matches.count <= 16 else {
            return message(EvidenceIssue.limit.message(for: receipt.clientName))
        }
        if let only = matches.first, matches.count == 1 { return open(only) }
        if matches.isEmpty { return message("No matching line. Choose a source to read.") }
        message("More than one match. Choose a source.", choices: matches)
    }

    func browse(_ run: EvidenceReceipt) {
        load(run) { visit, result in
            let sources = result.sources.map {
                EvidencePassage(run: run, result: result, source: $0)
            }
            guard let first = sources.first else {
                return visit.message("\(run.name) has no recorded sources.")
            }
            if sources.count == 1 { return visit.open(first) }
            visit.message("Choose a source from \(run.name).", choices: sources)
        }
    }

    func message(_ message: String, choices: [EvidencePassage] = []) {
        displayed = nil
        self.choices = choices
        display(message, as: "Check")
    }

    func open(_ passage: EvidencePassage) {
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

extension EvidenceVisit {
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
