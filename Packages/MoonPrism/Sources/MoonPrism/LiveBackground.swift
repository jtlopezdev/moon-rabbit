// Copyright (c) 2027 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// A colored stretch of unwritten padding. Coordinates are zero-based
/// in the displayed viewport. The columns do not contribute text.
public struct LiveBackgroundRun: Sendable, Equatable {
    public let row: Int
    public let columns: Range<Int>
    public let color: LiveColor
}

// Keep a single margin in the row's existing optional slot. A native
// marker buffer also fits there. Only mixed or split runs need a box.
enum LiveRowExtras: Sendable {
    case fill(LiveFill)
    case markers(ContiguousArray<LiveCommandAnchor>)
    indirect case shared([LiveCommandAnchor], LiveFills)

    init?(anchors: [LiveCommandAnchor], fills: LiveFills) {
        if fills.isEmpty {
            guard !anchors.isEmpty else { return nil }
            self = .markers(ContiguousArray(anchors))
        } else if anchors.isEmpty, let first = fills.single {
            self = .fill(first)
        } else {
            self = .shared(anchors, fills)
        }
    }

    var anchors: [LiveCommandAnchor] {
        switch self {
        case .fill: []
        case .markers(let anchors): Array(anchors)
        case .shared(let anchors, _): anchors
        }
    }

    var fills: LiveFills {
        switch self {
        case .fill(let fill): LiveFills(first: fill)
        case .markers: LiveFills()
        case .shared(_, let fills): fills
        }
    }
}

struct LiveFill: Sendable, Equatable {
    // Like cell fragments, stored runs are bounded by LiveSize.maximumColumns.
    // Clamp erase commands to the grid before narrowing their coordinates.
    private let bounds: Range<UInt16>
    let color: LiveColor
    var columns: Range<Int> { Int(bounds.lowerBound)..<Int(bounds.upperBound) }

    init(columns: Range<Int>, color: LiveColor) {
        bounds = UInt16(columns.lowerBound)..<UInt16(columns.upperBound)
        self.color = color
    }
}

// Build an ordered, coalesced list without allocating for its first run.
struct LiveFills: Sendable, Equatable {
    private var first: LiveFill?
    private var rest = [LiveFill]()

    init(first: LiveFill? = nil) { self.first = first }

    var single: LiveFill? { rest.isEmpty ? first : nil }
    var last: LiveFill? { rest.last ?? first }
    var isEmpty: Bool { first == nil }

    func forEachRun(_ visit: (LiveFill) -> Void) {
        if let first { visit(first) }
        for run in rest { visit(run) }
    }

    mutating func add(_ range: Range<Int>, color: LiveColor?) {
        guard !range.isEmpty, let color else { return }
        guard let last else {
            first = LiveFill(columns: range, color: color)
            return
        }
        guard last.columns.upperBound == range.lowerBound, last.color == color else {
            rest.append(LiveFill(columns: range, color: color))
            return
        }
        let merged = LiveFill(columns: last.columns.lowerBound..<range.upperBound, color: color)
        if rest.isEmpty { first = merged } else { rest[rest.count - 1] = merged }
    }

    mutating func add(_ fills: Self, in range: Range<Int>, offset: Int = 0) {
        fills.forEachRun { fill in
            let span = fill.columns.clamped(to: range)
            if span.isEmpty { return }
            add((span.lowerBound + offset)..<(span.upperBound + offset), color: fill.color)
        }
    }

    mutating func add(_ cells: ArraySlice<LiveCell>) {
        for index in cells.indices {
            add(index..<(index + 1), color: cells[index].style.background)
        }
    }

    func paint(_ range: Range<Int>, in cells: inout [LiveCell]) {
        forEachRun { fill in
            for column in fill.columns.clamped(to: range) {
                cells[column].style.background = fill.color
            }
        }
    }
}

extension LiveRowGrid {
    var anchors: [LiveCommandAnchor] {
        get { extras?.anchors ?? [] }
        set { extras = LiveRowExtras(anchors: newValue, fills: fills) }
    }

    // The stored prefix always wins. A sequential print can consume paint
    // without allocating or updating a run on every keystroke.
    var fills: LiveFills {
        get { extras?.fills ?? LiveFills() }
        set { extras = LiveRowExtras(anchors: anchors, fills: newValue) }
    }

    static func blank(columns: Int, background: LiveColor?) -> Self {
        var line = Self()
        if let background {
            line.extras = .fill(LiveFill(columns: 0..<columns, color: background))
        }
        return line
    }

    // Only the final fragment of a reflowed row owns its trailing padding.
    // A fill can be clipped by the new edge but never generates another row.
    mutating func carryPadding(from source: Self, columns: Int) {
        guard !source.fills.isEmpty || !fills.isEmpty else { return }
        var next = LiveFills()
        let end = source.count + columns - count
        next.add(source.fills, in: source.count..<end, offset: count - source.count)
        if next != fills { fills = next }
    }

    // A cell edit can fall entirely in padding. Move those runs without
    // allocating a rectangular row or replacing the original text storage.
    mutating func shiftPadding(_ delta: Int, at start: Int, columns: Int, color: LiveColor?) {
        if extras == nil, delta > 0, start >= count {
            extras = color.map { .fill(LiveFill(columns: start..<(start + delta), color: $0)) }
            return
        }
        guard color != nil || !fills.isEmpty else { return }
        var next = LiveFills()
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
        var next = LiveFills()
        next.add(fills, in: count..<start)
        if start < columns { next.add(start..<Swift.min(columns, range.upperBound), color: color) }
        next.add(fills, in: range.upperBound..<Int.max)
        fills = next
    }

    func visibleFills(_ columns: Int, visit: (Range<Int>, LiveColor) -> Void) {
        if count > columns {
            // Clipping the alternate page can expose interior holes as padding.
            var result = LiveFills()
            for index in visibleTextColumns(columns)..<cut(at: columns) {
                result.add(index..<(index + 1), color: self[index].style.background)
            }
            result.forEachRun { visit($0.columns, $0.color) }
            return
        }
        fills.forEachRun { fill in
            let visible = fill.columns.clamped(to: count..<columns)
            if !visible.isEmpty { visit(visible, fill.color) }
        }
    }
}

extension LivePage {
    var viewportBackgrounds: [LiveBackgroundRun] {
        var result = [LiveBackgroundRun]()
        for (row, index) in visibleRows.enumerated() {
            let line = physicalRow(at: index)
            guard line.extras != nil || line.count > columns else { continue }
            line.visibleFills(columns) { columns, color in
                result.append(LiveBackgroundRun(row: row, columns: columns, color: color))
            }
        }
        return result
    }
}
