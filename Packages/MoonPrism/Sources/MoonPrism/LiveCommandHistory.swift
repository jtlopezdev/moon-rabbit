// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// An OSC 133 prompt in the current document. Positions count from the oldest
/// retained row. Only complete, line-aligned output has a selectable row range.
public struct LiveCommandLocation: Equatable, Sendable {
    public let row: Int
    public let column: Int
    public let status: UInt8?
    public let completed: Bool
    public let outputRows: Range<Int>?
}

// Anchors travel with the grid, including through history eviction and reflow.
// No command text, process identifier or unbounded event log is retained.
struct LiveCommandAnchor: Sendable {
    enum Kind: Sendable { case prompt, input, output, end }
    let sequence: UInt64
    let kind: Kind
    var column: Int
    var status: UInt8?
    var completed = false
}

extension LiveCommandAnchor.Kind {
    // B and I mark an insertion point, which can be past the last printed
    // prompt cell. Keep that distinction even when a resize ends at the cut.
    func column(at cursor: Cursor) -> Int {
        cursor.column + (self == .input && cursor.pending ? 1 : 0)
    }
}

extension LiveRowGrid {
    mutating func mark(_ anchor: LiveCommandAnchor) {
        guard extras != nil else {
            extras = .markers([anchor])
            return
        }
        var next = anchors
        next.removeAll { $0.kind == anchor.kind && $0.column == anchor.column }
        next.append(anchor)
        anchors = next
    }

    mutating func shiftAnchors(by delta: Int, from start: Int, columns: Int) {
        guard !anchors.isEmpty else { return }
        // The right cut is either the end of the deletion or the beginning
        // of the suffix that insertion pushes off the page.
        let end = (delta > 0 ? columns : start) - delta
        for cut in [start, end] where bisectsWideGlyph(at: cut) {
            anchors.removeAll { ((cut - 1)...cut).contains($0.column) }
        }
        anchors = anchors.compactMap { anchor in
            guard anchor.column >= start else { return anchor }
            var moved = anchor
            moved.column += delta
            return (start..<columns).contains(moved.column) ? moved : nil
        }
    }

    mutating func eraseAnchors(_ range: Range<Int>) {
        guard !anchors.isEmpty, !range.isEmpty else { return }
        let start = range.lowerBound - (bisectsWideGlyph(at: range.lowerBound) ? 1 : 0)
        let end = range.upperBound + (bisectsWideGlyph(at: range.upperBound) ? 1 : 0)
        // Zsh marks the new prompt before clearing from the cursor. Keep
        // that boundary, but retire a completed prompt on either erased cell.
        anchors.removeAll {
            (start..<end).contains($0.column) && ($0.column != range.lowerBound || $0.completed)
        }
    }

    private func bisectsWideGlyph(at column: Int) -> Bool {
        column > 0 && column < count && self[column].width == 0
    }

    mutating func complete(_ id: UInt64, status: UInt8?) -> Bool {
        guard let index = anchors.firstIndex(where: { $0.sequence == id && $0.kind == .prompt })
        else { return false }
        anchors[index].completed = true
        anchors[index].status = status
        return true
    }
}

struct LiveCommandHistory: Sendable {
    private var sequence: UInt64 = 0
    var hasStarted: Bool { sequence != 0 }
    private var identity: String?
    private var open = false
    private var started = false
    private var reportsClick = false
    private var movesByLine = false

    mutating func record(_ marker: LiveParserPrompt, in page: inout LivePage) {
        switch marker.action {
        case "A", "N", "P":
            begin(marker, in: &page)
        case "B", "I":
            guard open, !started else { return }
            identity = marker.identity ?? identity
            if reportsClick || movesByLine { page.anchor(sequence, .input) }
        default: update(marker, in: &page)
        }
    }

    private mutating func begin(_ marker: LiveParserPrompt, in page: inout LivePage) {
        guard marker.kind == "i" || marker.action == "N" && marker.kind == "s" else { return }
        sequence &+= 1
        open = true
        started = false
        reportsClick = marker.reportsClick
        movesByLine = marker.movesByLine
        identity = marker.identity
        page.anchor(sequence, .prompt)
    }

    private mutating func update(_ marker: LiveParserPrompt, in page: inout LivePage) {
        guard open, marker.identity == nil || marker.identity == identity else { return }
        if marker.action == "C", !started {
            started = true
            page.anchor(sequence, .output)
        } else if marker.action == "D" {
            guard started || marker.hasStatusField else { return }
            open = false
            guard started else { return }
            page.complete(sequence, status: marker.status)
            page.anchor(sequence, .end)
        }
    }
}

extension LivePage {
    mutating func anchor(_ sequence: UInt64, _ kind: LiveCommandAnchor.Kind) {
        lines[row].mark(
            LiveCommandAnchor(sequence: sequence, kind: kind, column: kind.column(at: cursor)))
    }

    mutating func complete(_ id: UInt64, status: UInt8?) {
        for index in lines.indices.reversed() {
            if lines[index].complete(id, status: status) { return }
        }
        for index in retained.indices.reversed() {
            var line = retained[index]
            if line.complete(id, status: status) {
                retained[index] = line
                return
            }
        }
    }

    var containsPrompt: Bool {
        let hasMark: (LiveRowGrid) -> Bool = { $0.anchors.contains { $0.kind == .prompt } }
        return lines.contains(where: hasMark) || retained.reversed().contains(where: hasMark)
    }

    func commandLocations() -> [LiveCommandLocation] {
        var history = LiveCommandIndex()
        for (row, line) in retained.enumerated() { history.record(line, row: row) }
        for (row, line) in lines.enumerated() { history.record(line, row: historyCount + row) }
        return history.locations
    }
}

private struct LiveCommandIndex {
    var prompts = [(row: Int, anchor: LiveCommandAnchor)]()
    var starts = [UInt64: Int]()
    var ends = [UInt64: Int]()

    mutating func record(_ line: LiveRowGrid, row: Int) {
        for mark in line.anchors {
            switch mark.kind {
            case .input: break
            case .prompt: prompts.append((row, mark))
            case .output: starts[mark.sequence] = mark.column == 0 ? row : nil
            case .end: ends[mark.sequence] = mark.column == 0 ? row : nil
            }
        }
    }

    var locations: [LiveCommandLocation] {
        prompts.sorted { $0.anchor.sequence < $1.anchor.sequence }.map { row, anchor in
            var output: Range<Int>?
            if let start = starts[anchor.sequence], let end = ends[anchor.sequence],
                start >= row && start < end
            {
                output = start..<end
            }
            return LiveCommandLocation(
                row: row, column: anchor.column, status: anchor.status, completed: anchor.completed,
                outputRows: output)
        }
    }
}

extension LiveCommandHistory {
    // A shell may explicitly enable a click on its editable input. Ignore
    // history, clicks before B, and any row other than the live cursor row.
    func click(in page: LivePage, column: Int, row: Int, applicationCursor: Bool) -> [UInt8] {
        guard open, !started, !page.alternate, page.reader == nil, row == page.row,
            (0..<page.columns).contains(column), !page.pending
        else { return [] }
        let line = page.lines[row]
        guard
            let start = line.anchors.last(where: { $0.sequence == sequence && $0.kind == .input }),
            start.column <= min(column, page.column), column < line.count
        else { return [] }
        if reportsClick { return Array("\u{1b}[<0;\(column + 1);\(row + 1)M".utf8) }
        let range = min(column, page.column)..<max(column, page.column)
        // Never guess how a shell counts wide characters or unwritten columns.
        guard movesByLine, range.upperBound <= line.count, !line[column].text.isEmpty,
            line[range].allSatisfy({ $0.width == 1 && !$0.style.concealed && !$0.text.isEmpty })
        else { return [] }
        let arrow = (applicationCursor ? "\u{1b}O" : "\u{1b}[") + (column < page.column ? "D" : "C")
        return Array(String(repeating: arrow, count: range.count).utf8)
    }
}
