// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension PrismTerminalView {
    // AppKit still lays out only the viewport. Expose additional rows to AX
    // only while they are needed to describe the user's selection.
    var historyReading: PrismHistoryReading? {
        guard selectionDrag != .cancelled, let firstPoint = historySelections.map(\.first).min(),
            let lastPoint = historySelections.map(\.last).max(),
            let document = fileSession?.machine.document
        else { return nil }
        // Several AX calls can describe one event. A new selection or frame
        // retires this projection. Never retain an intermediate paint.
        if displayedRevision != nil, let historyReadingCache { return historyReadingCache }
        let viewport = document.viewport
        let first = min(viewport.lowerBound, firstPoint.row)
        let end = max(viewport.upperBound, lastPoint.row + 1)
        guard first < viewport.lowerBound || end > viewport.upperBound,
            let sample = document.text(in: first..<end)
        else { return nil }
        let reading = PrismHistoryReading(
            sample, first: first, viewport: viewport, selections: historySelections)
        if displayedRevision != nil { historyReadingCache = reading }
        return reading
    }
}

/// Translate among document row positions, the viewport's TextKit offsets
/// and the joined UTF-16 offsets exposed to assistive clients.
struct PrismHistoryReading {
    let document: PrismViewReading
    let ranges: [NSRange]
    var selected: NSRange { ranges[0] }
    let visible: NSRange
    private let viewport: NSRange
    private let rows: Rows

    init?(
        _ sample: (text: String, joins: [Bool]), first: Int,
        viewport: Range<Int>, selections: [PrismHistorySelection]
    ) {
        let rows = Rows(first: first, text: sample.text)
        let document = PrismViewReading(sample.text, joins: sample.joins)
        let mapped = selections.compactMap { selection -> NSRange? in
            guard let start = rows.index(selection.first), let end = rows.index(selection.last),
                start <= end
            else { return nil }
            return document.logical(NSRange(start..<end))
        }
        guard !mapped.isEmpty, mapped.count == selections.count,
            let window = rows.range(viewport)
        else { return nil }
        self.rows = rows
        self.viewport = window
        self.document = document
        ranges = mapped
        visible = document.logical(window)
    }

    // Measure glyphs only for the rows requested by the client. In particular
    // querying one run must not create styled text for the entire history.
    @MainActor
    func attributed(_ range: NSRange, in view: PrismTerminalView) -> NSAttributedString? {
        guard let ends = endpoints(for: range) else { return nil }
        if range.length == 0 { return NSAttributedString(string: "") }
        guard
            let selection = view.fileSession?.machine.document.selection(
                from: ends.first, to: ends.last)
        else { return nil }
        return view.historyPassage(selection)
    }

    @MainActor
    func style(at index: Int, in view: PrismTerminalView) -> NSRange {
        let range = NSRange(location: index, length: 1)
        guard let span = document.physical(range) else { return PrismViewReading.missing }
        if document.text.character(at: index) == 10 { return range }
        let point = rows.position(span.location)
        guard let row = view.historyText(point.row..<(point.row + 1))?.text,
            point.offset < row.length
        else { return PrismViewReading.missing }
        var style = NSRange()
        _ = row.attributes(at: point.offset, effectiveRange: &style)
        style.location += span.location - point.offset
        return document.logical(style)
    }

    func endpoints(for range: NSRange) -> (first: PrismPosition, last: PrismPosition)? {
        guard let physical = document.physical(range),
            range.terminalTextRange(in: document.text as String) != nil
        else { return nil }
        return (rows.position(physical.location), rows.position(NSMaxRange(physical)))
    }

    func logical(_ local: NSRange) -> NSRange {
        guard local.location >= 0, local.length >= 0,
            local.location <= viewport.length - local.length
        else { return PrismViewReading.missing }
        return document.logical(
            NSRange(location: viewport.location + local.location, length: local.length))
    }

    // Frames may cover a visible fragment. A disjoint native selection must
    // fit in its entirety or none of its ranges may change.
    func local(_ range: NSRange, clipping: Bool = false) -> NSRange? {
        guard let span = document.physical(range),
            clipping || range.terminalTextRange(in: document.text as String) != nil
        else { return nil }
        let start = max(span.location, viewport.location)
        let end = min(NSMaxRange(span), NSMaxRange(viewport))
        guard start < end || (span.length == 0 && start == end),
            clipping || end - start == span.length
        else { return nil }
        return NSRange(location: start - viewport.location, length: end - start)
    }

    private struct Rows {
        let first: Int
        let starts: [Int]
        let length: Int

        init(first: Int, text: String) {
            self.first = first
            var starts = [0]
            for (index, unit) in text.utf16.enumerated() where unit == 10 {
                starts.append(index + 1)
            }
            self.starts = starts
            length = text.utf16.count
        }

        func position(_ index: Int) -> PrismPosition {
            let row = starts.lastIndex { $0 <= index } ?? 0
            return PrismPosition(row: first + row, offset: index - starts[row])
        }

        func index(_ point: PrismPosition) -> Int? {
            let row = point.row - first
            guard starts.indices.contains(row), point.offset >= 0,
                point.offset <= end(row) - starts[row]
            else { return nil }
            return starts[row] + point.offset
        }

        func range(_ rows: Range<Int>) -> NSRange? {
            let firstRow = rows.lowerBound - first
            let lastRow = rows.upperBound - first - 1
            guard starts.indices.contains(firstRow), starts.indices.contains(lastRow) else {
                return nil
            }
            return NSRange(starts[firstRow]..<end(lastRow))
        }

        private func end(_ row: Int) -> Int {
            starts.indices.contains(row + 1) ? starts[row + 1] - 1 : length
        }
    }
}
