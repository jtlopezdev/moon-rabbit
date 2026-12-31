// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension EvidenceVisit {
    var selectedView: KeptTextView? {
        guard displayed != nil, let text = reader?.textView,
            text.window?.firstResponder === text
        else { return nil }
        return text
    }
}

extension TerminalApplicationDelegate {
    var checkedQuestionSource: EvidenceVisit? {
        guard let window = windowSelection().key as? TerminalWindow,
            let visit = window.sharingSidebar?.panel?.visit, visit.isCurrent,
            let view = visit.selectedView, view.selectedRange().length > 0
        else { return nil }
        return visit
    }

    func askFromResult(_ visit: EvidenceVisit) {
        guard let activity = copyActivity, let view = visit.selectedView,
            let host = view.window as? TerminalWindow, let source = visit.displayed
        else { return }
        guard view.selectedRanges.count == 1 else { return explainSeparatePassages(in: host) }
        let range = view.selectedRange()
        guard let indices = range.terminalTextRange(in: source.output) else {
            return explainReadingFailure(
                .partialCharacter, scope: .selection, in: host, sharing: true)
        }
        let passage = String(source.output[indices])
        let original = EvidenceOrigin(visit: visit, source: source, range: range)
        let reading = makeSharedReading(
            passage, activity: activity, sourceTitle: "Show in Check"
        ) {
            original.reveal(passage)
        }
        visit.done()
        readers.present(reading, beside: host)
        reading.sharing?.question.selectText(nil)
    }
}

/// A follow-up retains only its own selected text. The original result must
/// still belong to the reviewed pairing when Show in Check is used.
@MainActor
private struct EvidenceOrigin {
    weak var receipt: EvidenceReceipt?
    private weak var run: EvidenceReceipt?
    private let item: EvidenceSource.ID?
    private let range: NSRange

    init(visit: EvidenceVisit, source: EvidencePassage, range: NSRange) {
        receipt = visit.receipt
        run = source.run
        item = source.source?.id
        self.range = range
    }

    func reveal(_ text: String) -> Bool {
        guard let receipt, let panel = receipt.source?.reader?.sidebar?.panel,
            panel.sidebar.pairing?.canAct == true,
            let visit = EvidenceVisit(panel: panel, receipt: receipt),
            let source = lookup(in: visit),
            let indices = range.terminalTextRange(in: source.output),
            source.output[indices].utf8.elementsEqual(text.utf8)
        else { return false }
        panel.check(visit, restoring: source)
        if let reading = visit.reader { visit.reveal(range, in: reading) }
        return visit.selectedView != nil
    }

    private func lookup(in visit: EvidenceVisit) -> EvidencePassage? {
        guard let item else { return EvidencePassage(selection: visit.selection) }
        guard let run, visit.scope.contains(run),
            let result = run.frozen,
            let source = result.sources.first(where: { $0.id == item })
        else { return nil }
        return EvidencePassage(run: run, result: result, source: source)
    }
}

/// Names are for people. A source keeps its receipt and opaque ID
/// even when two jobs print byte-identical lines.
@MainActor
struct EvidencePassage {
    let run: EvidenceReceipt?
    let source: EvidenceSource?
    let row: EvidenceRow?
    let output: String
    let name: String
    let occurrence: Int?

    init(selection: String, row: EvidenceRow? = nil) {
        name = EvidenceQuote.selection
        source = nil
        run = nil
        occurrence = nil
        self.row = row
        output = selection
    }

    init(
        run: EvidenceReceipt, result: EvidenceResult, source: EvidenceSource,
        row: EvidenceRow? = nil
    ) {
        self.run = run
        self.source = source
        name = run.name
        self.row = row
        output = source.output
        let prefix = source.menuPrefix
        let matches = result.sources.filter { $0.menuPrefix == prefix }
        occurrence =
            matches.count > 1
            ? matches.firstIndex(where: { $0.id == source.id }).map { $0 + 1 } : nil
    }

    var sourceTitle: String {
        guard let source else { return name }
        guard let command = source.command else { return "\(name) · \(source.label)" }
        return "\(name) · Exit \(command.exit)"
    }

    var title: String {
        guard let row else { return sourceTitle }
        return "\(sourceTitle) · Line \(row.number)"
    }

    var menuName: String {
        guard let source else { return title }
        let prefix = occurrence.map { "Occurrence \($0) · " } ?? ""
        guard source.command != nil else { return prefix + title }
        let label = String(source.label.map { $0.isWhitespace ? " " : $0 })
        return "\(prefix)\(title) · \(label)"
    }

    var details: String? {
        guard let source, let command = source.command else { return nil }
        return "\(source.label)\n\nFolder\n\(command.directory)\n\nExit \(command.exit)"
    }

    /// Match context changes only the local scroll position. A find result
    /// and Show in Check should have as much context as a quoted row.
    func reveal(_ range: NSRange, in text: KeptTextView) -> String {
        text.setSelectedRange(range)
        text.scrollRangeToVisible(range)
        let excerpt = SharedExcerpt(id: "local", text: output)
        guard let location = excerpt.resolve(excerpt.citation(for: range)) else {
            return sourceTitle
        }
        text.completeVisibleContext(excerpt.nearbyPassages(for: location) + [range])
        return sourceTitle + " · " + location.description.capitalized
    }
}

extension EvidenceSource {
    // Newlines fold into spaces in the menu. Keep the full label but mark
    // similar beginnings before the system can truncate their distinguishing tails.
    fileprivate var menuPrefix: String {
        label.prefix(36).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
