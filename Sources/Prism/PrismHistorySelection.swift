// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension PrismTerminalView {
    var historySelection: PrismHistorySelection? { historySelections.first }

    var historyPlainText: String? {
        guard let document = fileSession?.machine.document else { return nil }
        let parts = historySelections.compactMap { document.text(for: $0) }
        guard parts.count == historySelections.count else { return nil }
        return parts.joined(separator: "\n")
    }

    override func selectAll(_ sender: Any?) {
        guard let machine = fileSession?.machine, machine.historyCount > 0,
            let last = machine.document.rows.last, let end = machine.document.end(of: last)
        else { return super.selectAll(sender) }
        selectHistory(from: PrismPosition(row: 0, offset: 0), to: end)
    }

    func selectHistory(from start: PrismPosition, to end: PrismPosition) {
        guard let document = fileSession?.machine.document else { return }
        if start == end {
            guard document.contains(start) else { return }
            setSelectedRange(NSRange(location: visibleOffset(start, in: document), length: 0))
            return
        }
        guard let selection = document.selection(from: start, to: end) else { return }
        selectHistory([selection])
    }

    func selectHistory(_ selections: [PrismHistorySelection]) {
        liveFind?.cancel()
        let changed = historySelections != selections
        historySelections = selections
        projectHistory(notify: changed)
    }

    // TextKit paints only the intersection. Keep the logical selection even
    // when both endpoints lie entirely above or below its current storage.
    func projectHistory(notify: Bool = false) {
        guard let selection = historySelection, let document = fileSession?.machine.document
        else { return }
        var ranges = historySelections.compactMap { span -> NSValue? in
            let first = visibleOffset(span.first, in: document)
            let last = visibleOffset(span.last, in: document)
            return first < last ? NSValue(range: NSRange(first..<last)) : nil
        }
        if ranges.isEmpty {
            let location = visibleOffset(selection.first, in: document)
            ranges = [NSValue(range: NSRange(location: location, length: 0))]
        }
        if selectedRanges != ranges {
            projectSelections(ranges)
        } else if notify {
            // A change entirely outside the viewport has no TextKit notification.
            NSAccessibility.post(element: self, notification: .selectedTextChanged)
        }
    }

    private func visibleOffset(_ position: PrismPosition, in document: PrismDocument) -> Int {
        let row = position.row - document.viewport.lowerBound
        guard row >= 0 else { return 0 }
        guard row <= rowBreaks.count else { return string.utf16.count }
        return (row == 0 ? 0 : rowBreaks[row - 1] + 1) + position.offset
    }

    func position(at index: Int, in document: PrismDocument) -> PrismPosition {
        let row = rowBreaks.firstIndex { $0 >= index } ?? rowBreaks.count
        let start = row == 0 ? 0 : rowBreaks[row - 1] + 1
        return PrismPosition(row: document.viewport.lowerBound + row, offset: index - start)
    }

    // Evaluate against both immutable frames before replacing the presented
    // machine. A repeated line at the old viewport coordinates is insufficient.
    func prepareSelection(from previous: PrismMachine, to next: PrismMachine) {
        let old = previous.document
        let current = next.document
        let moved = current.viewportMoved(from: old)
        if edgeDrag?.advancing == true {
            historySelections = []
            return
        }
        if moved || edgeDrag?.survives(from: old, to: current) == false { cancelSelectionDrag() }
        guard selectionDrag != .cancelled else {
            historySelections = []
            return
        }
        let selected = moved ? selectionForResize(in: old) : historySelections
        guard !selected.isEmpty else { return }
        historySelections = current.carry(selected, from: old)
        if historySelections.isEmpty { projectSelection(NSRange(location: 0, length: 0)) }
    }

    func selectionForResize(in old: PrismDocument) -> [PrismHistorySelection] {
        guard selectionDrag == .idle else { return [] }
        guard historySelections.isEmpty else { return historySelections }
        let ranges = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        let spans = ranges.compactMap { range in
            old.selection(
                from: position(at: range.location, in: old),
                to: position(at: NSMaxRange(range), in: old))
        }
        return spans.count == ranges.count ? spans : []
    }

    func historyText(_ rows: Range<Int>) -> (text: NSAttributedString, joins: [Bool])? {
        guard let machine = fileSession?.machine, let content = machine.document.content(in: rows)
        else { return nil }
        var breaks = [Int]()
        let text = paint.text(content.lines, breaks: &breaks, stored: !machine.alternate)
        return (text, content.joins)
    }

    func historyPassage(_ selection: PrismHistorySelection) -> NSAttributedString? {
        guard let sample = historyText(selection.rows) else { return nil }
        let reading = PrismHistoryReading(
            (sample.text.string, sample.joins), first: selection.first.row,
            viewport: selection.rows, selections: [selection])
        guard let reading else { return nil }
        return reading.document.attributed(sample.text, in: reading.selected)
    }
}
