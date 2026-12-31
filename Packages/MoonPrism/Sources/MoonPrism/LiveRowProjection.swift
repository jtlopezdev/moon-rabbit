// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

extension LiveRowGrid {
    // A wide glyph clipped by the alternate page's right edge contributes
    // neither half. Preserve a visible trailing continuation for the reader.
    func visiblePrefix(_ columns: Int) -> Slice<Self> {
        prefix(count > columns ? cut(at: columns) : columns)
    }

    func visible(_ columns: Int, padded: Bool = true) -> [LiveCell] {
        let fits = count == columns || (!padded && count < columns)
        if fits { return storedCells() }
        var view = Array(visiblePrefix(columns))
        if padded { view += repeatElement(LiveCell(), count: columns - view.count) }
        return view
    }

    func reading(_ columns: Int) -> ReadingRow {
        let sample = visiblePrefix(columns).map { cell -> ReadingCell in
            if cell.text.isEmpty { return .blank }
            if cell.style.concealed { return .concealed(wide: cell.width == 2) }
            return .text(cell.text, wide: cell.width == 2)
        }
        return ReadingRow(cells: sample, continuesPrevious: joined)
    }

    func append(to output: inout String) {
        output += projected(count)
    }

    func textRow(_ columns: Int) -> LiveTextRow {
        var visible = visiblePrefix(columns)
        if self.count > columns {
            // Offscreen ink can leave unwritten cells at the visible edge.
            // Keep printed spaces, masks and visible wide continuations.
            while let cell = visible.last, cell.width == 1 && cell.text.isEmpty {
                visible.removeLast()
            }
        }
        let text = projected(visible.count)
        return (text, columns - visible.count, joined, visible.first?.width == 2)
    }
}

extension LivePage {
    func textRows() -> [LiveTextRow] {
        (0..<(historyCount + rows)).map { physicalRow(at: $0).textRow(columns) }
    }

    func export() -> String {
        var result = ""
        for index in 0..<(historyCount + rows) {
            let line = physicalRow(at: index)
            if index > 0 && !line.joined { result.append("\n") }
            line.append(to: &result)
        }
        if !result.isEmpty { result.append("\n") }
        return result
    }
}
