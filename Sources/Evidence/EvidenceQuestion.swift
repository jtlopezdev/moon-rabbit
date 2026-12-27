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
