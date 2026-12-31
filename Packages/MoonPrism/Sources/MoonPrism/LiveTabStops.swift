// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

/// Both pages use the same stops. Keep positions beyond the current width
/// so a narrow layout never loses a stop or recreates a cleared one.
struct LiveTabStops: Sendable {
    private static let defaults = Array(stride(from: 8, to: LiveSize.maximumColumns, by: 8))
    private var stops = defaults

    mutating func set(at column: Int) {
        let index = stops.firstIndex { $0 >= column } ?? stops.endIndex
        if index == stops.endIndex || stops[index] != column {
            stops.insert(column, at: index)
        }
    }

    mutating func clear(_ mode: Int, at column: Int) {
        switch mode {
        case 0: stops.removeAll { $0 == column }
        case 3: stops.removeAll()
        default: break
        }
    }

    // Count only stops strictly in the direction of travel. Even a request
    // for 65,535 stops needs at most one pass over the configured columns.
    func destination(from column: Int, by count: Int) -> Int? {
        let index: Int
        if count > 0 {
            let first = stops.firstIndex { $0 > column } ?? stops.endIndex
            index = first + count - 1
        } else {
            let past = stops.firstIndex { $0 >= column } ?? stops.endIndex
            index = past + count
        }
        return stops.indices.contains(index) ? stops[index] : nil
    }
}

extension LiveTerminal {
    mutating func tab(by count: Int) {
        let edge = count > 0 ? page.columns - 1 : 0
        let column = tabs.destination(from: page.column, by: count) ?? edge
        page.move(row: page.row, column: column)
    }
}
