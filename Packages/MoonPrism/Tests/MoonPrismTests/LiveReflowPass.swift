// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

@testable import MoonPrism

// Keep the read audit separate from the real session's screen and reply predictions.
func checkReflowPass(_ source: [LiveCell], against view: [[LiveCell]]) {
    var reads = [Int]()
    let checked = source.indices.lazy.map { index in
        reads.append(index)
        return source[index]
    }
    var layout = LivePageLayout(columns: 37, rows: 32, history: LivePageHistory(limit: 2))
    var projections = [Int]()
    func take(_ range: Range<Int>) -> LiveRowGrid {
        LiveRowGrid(cells: Array(checked[range]))
    }
    layout.append(checked.count, origin: .independent, take: take) { piece in
        // The next piece can overwrite an erroneous projection at a cut.
        for column in 0...source.count {
            let pending = column == source.count
            let point = Cursor(row: 0, column: pending ? column - 1 : column, pending: pending)
            if piece.project(point, on: 0) != nil { projections.append(column) }
        }
    }
    layout.finish()
    #expect(reads == Array(0..<1_000))
    #expect(projections == Array(0...1_000))
    #expect(layout.total == 28)
    #expect(layout.output.map { $0.visible(37) } == Array(view.prefix(28)))
}
