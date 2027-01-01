// Copyright (c) 2027 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// A colored stretch of unwritten padding. Coordinates are zero-based
/// in the displayed viewport. The columns do not contribute text.
public struct LiveBackgroundRun: Sendable, Equatable {
    public let row: Int
    public let columns: Range<Int>
    public let color: LiveColor
}

// Keep uncommon data in the same optional slot. Rows shared by copies of
// a session or retained in scrollback never mutate these arrays in place.
final class LiveRowExtras: Sendable {
    let anchors: [LiveCommandAnchor]
    let fills: [LiveFill]

    init?(anchors: [LiveCommandAnchor], fills: [LiveFill]) {
        guard !anchors.isEmpty || !fills.isEmpty else { return nil }
        self.anchors = anchors
        self.fills = fills
    }
}

struct LiveFill: Sendable, Equatable {
    var columns: Range<Int>
    let color: LiveColor
}

extension Array where Element == LiveFill {
    mutating func add(_ range: Range<Int>, color: LiveColor?) {
        guard !range.isEmpty, let color else { return }
        if let last, last.columns.upperBound == range.lowerBound, last.color == color {
            self[endIndex - 1].columns = last.columns.lowerBound..<range.upperBound
        } else {
            append(LiveFill(columns: range, color: color))
        }
    }

    mutating func add(_ fills: Self, in range: Range<Int>, offset: Int = 0) {
        for fill in fills {
            let span = fill.columns.clamped(to: range)
            if span.isEmpty { continue }
            add((span.lowerBound + offset)..<(span.upperBound + offset), color: fill.color)
        }
    }

    mutating func add(_ cells: ArraySlice<LiveCell>) {
        for index in cells.indices {
            add(index..<(index + 1), color: cells[index].style.background)
        }
    }

    func paint(_ range: Range<Int>, in cells: inout [LiveCell]) {
        for fill in self {
            for column in fill.columns.clamped(to: range) {
                cells[column].style.background = fill.color
            }
        }
    }
}

extension LiveRowGrid {
    var hasAnchors: Bool { extras?.anchors.isEmpty == false }
    var anchors: [LiveCommandAnchor] {
        get { extras?.anchors ?? [] }
        set { extras = LiveRowExtras(anchors: newValue, fills: fills) }
    }

    // The stored prefix always wins. A sequential print can consume paint
    // without allocating or updating a run on every keystroke.
    var fills: [LiveFill] {
        get { extras?.fills ?? [] }
        set { extras = LiveRowExtras(anchors: anchors, fills: newValue) }
    }

    static func blank(columns: Int, background: LiveColor?) -> Self {
        var line = Self()
        if let background {
            line.fills = [LiveFill(columns: 0..<columns, color: background)]
        }
        return line
    }

    // Only the final fragment of a reflowed row owns its trailing padding.
    // A fill can be clipped by the new edge but never generates another row.
    mutating func carryPadding(from source: Self, columns: Int) {
        guard !source.fills.isEmpty || !fills.isEmpty else { return }
        var next = [LiveFill]()
        let end = source.count + columns - count
        next.add(source.fills, in: source.count..<end, offset: count - source.count)
        if next != fills { fills = next }
    }

    // A cell edit can fall entirely in padding. Move those runs without
    // allocating a rectangular row or replacing the original text storage.
    mutating func shiftPadding(_ delta: Int, at start: Int, columns: Int, color: LiveColor?) {
        guard color != nil || !fills.isEmpty else { return }
        var next = [LiveFill]()
        if start > count { next.add(fills, in: count..<start) }
        let suffix = count..<Int.max
        if delta > 0 {
            if start >= count { next.add(start..<(start + delta), color: color) }
            next.add(fills, in: (start..<(columns - delta)).clamped(to: suffix), offset: delta)
        } else {
            next.add(fills, in: ((start - delta)..<columns).clamped(to: suffix), offset: delta)
            next.add((columns + delta)..<columns, color: color)
        }
        fills = next
    }

    // An unchanged row keeps its original bounds through a temporary resize.
    // EL 0 discards even a hidden suffix, but only paints to the visible edge.
    mutating func paintPadding(_ range: Range<Int>, columns: Int, color: LiveColor?) {
        guard range.upperBound > count, color != nil || !fills.isEmpty else { return }
        let start = Swift.max(range.lowerBound, count)
        var next = [LiveFill]()
        next.add(fills, in: count..<start)
        if start < columns { next.add(start..<Swift.min(columns, range.upperBound), color: color) }
        next.add(fills, in: range.upperBound..<Int.max)
        fills = next
    }

    func visibleFills(_ columns: Int) -> [LiveFill] {
        if count > columns {
            // Clipping the alternate page can expose interior holes as padding.
            var result = [LiveFill]()
            for index in visibleTextColumns(columns)..<cut(at: columns) {
                result.add(index..<(index + 1), color: self[index].style.background)
            }
            return result
        }
        var result = [LiveFill]()
        result.add(fills, in: count..<columns)
        return result
    }
}

extension LivePage {
    var viewportBackgrounds: [LiveBackgroundRun] {
        var result = [LiveBackgroundRun]()
        for (row, index) in visibleRows.enumerated() {
            let line = physicalRow(at: index)
            guard line.extras != nil || line.count > columns else { continue }
            for fill in line.visibleFills(columns) {
                result.append(LiveBackgroundRun(row: row, columns: fill.columns, color: fill.color))
            }
        }
        return result
    }
}
