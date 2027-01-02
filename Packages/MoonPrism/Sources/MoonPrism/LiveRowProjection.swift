// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

extension LiveRowGrid {
    func storedCells() -> [LiveCell] {
        if tail == nil, head.coversStorage { return head.storage }
        var view = [LiveCell]()
        view.reserveCapacity(count)
        view.append(contentsOf: head.cells)
        if let tail { view.append(contentsOf: tail.cells) }
        return view
    }

    func project(_ length: Int, into bytes: inout [UInt8]) {
        head.project(length, into: &bytes)
        if length > head.count { tail?.project(length - head.count, into: &bytes) }
    }

    func sharesLayout(with other: Self) -> Bool {
        // Repainting empty padding preserves the identity of the stored text.
        guard joined == other.joined, head.sharesLayout(with: other.head) else { return false }
        if let tail, let next = other.tail { return tail.sharesLayout(with: next) }
        return tail == nil && other.tail == nil
    }

    // A wide glyph clipped by the alternate page's right edge contributes
    // neither half. Preserve a visible trailing continuation for the reader.
    func visiblePrefix(_ columns: Int) -> Slice<Self> {
        prefix(count > columns ? cut(at: columns) : columns)
    }

    func visible(_ columns: Int, padded: Bool = true) -> [LiveCell] {
        let fits = count == columns || (!padded && count < columns)
        if fits { return storedCells() }
        var view = Array(visiblePrefix(columns))
        if padded {
            let start = view.count
            view += repeatElement(LiveCell(), count: columns - start)
            if count < columns { fills.paint(start..<columns, in: &view) }
        }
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

    func visibleTextColumns(_ columns: Int) -> Int {
        guard count > columns else { return count }
        // Offscreen ink can leave unwritten cells at the visible edge.
        // Keep printed spaces, masks and visible wide continuations.
        var visible = visiblePrefix(columns)
        while let cell = visible.last, cell.width == 1 && cell.text.isEmpty {
            visible.removeLast()
        }
        return visible.count
    }

    func textRow(_ columns: Int) -> LiveTextRow {
        var bytes = [UInt8]()
        return textRow(columns, into: &bytes)
    }

    func textRow(_ columns: Int, into bytes: inout [UInt8]) -> LiveTextRow {
        let length = visibleTextColumns(columns)
        bytes.removeAll(keepingCapacity: true)
        bytes.reserveCapacity(length)
        project(length, into: &bytes)
        let text = String(decoding: bytes, as: UTF8.self)
        return (text, columns - length, joined, length > 0 && self[0].width == 2)
    }
}

extension LivePage {
    func cells(padded: Bool) -> [[LiveCell]] {
        if padded || (reader != nil && historyView.isEmpty) {
            return visibleRows.map { physicalRow(at: $0).visible(columns, padded: padded) }
        }
        var cells = historyView
        if cells.count == rows { return cells }
        cells.reserveCapacity(rows)
        for line in lines.prefix(rows - historyView.count) {
            cells.append(line.visible(columns, padded: false))
        }
        return cells
    }

    // Read the flag in place. A selection walk or a frame of wrap flags
    // should not copy the rows and their cell buffers.
    func joined(at index: Int) -> Bool {
        if index < historyCount { return retained[index].joined }
        return lines[index - historyCount].joined
    }

    var viewportJoins: [Bool] {
        visibleRows.map { joined(at: $0) }
    }

    func sharesRows(_ rows: Range<Int>, with old: Self) -> Bool {
        rows.allSatisfy { row in
            physicalRow(at: visibleRows.lowerBound + row).sharesLayout(
                with: old.physicalRow(at: old.visibleRows.lowerBound + row))
        }
    }

    var viewportClips: [LiveRowClip] {
        let below = visibleRows.upperBound
        let continues = below < historyCount + rows && joined(at: below)
        var previousHidden = true
        return visibleRows.map { index in
            let line = physicalRow(at: index)
            let start = line.origin == .detached || (line.joined && previousHidden)
            previousHidden = line.count > columns
            let end = previousHidden || (index + 1 == below && continues)
            return (start, end)
        }
    }

    func captureViewport(byteLimit: Int) -> ReadingCapture {
        let sample = visibleRows.lazy.map { index in
            physicalRow(at: index).reading(columns)
        }
        return Reading.capture(rows: sample, byteLimit: byteLimit)
    }

    func textRows() -> [LiveTextRow] {
        textRows(in: 0..<(historyCount + rows))
    }

    func textRows(in range: Range<Int>) -> [LiveTextRow] {
        var bytes = [UInt8]()
        return range.map { physicalRow(at: $0).textRow(columns, into: &bytes) }
    }

    func export() -> String {
        let range = 0..<(historyCount + rows)
        var result = projectText(
            in: range, length: { $0.count },
            beginRow: { index, joined, bytes in
                if index > 0 && !joined { bytes.append(10) }
            })
        if !result.isEmpty { result.append("\n") }
        return result
    }

    func projectText(
        in range: Range<Int>, length: (LiveRowGrid) -> Int,
        beginRow: (Int, Bool, inout [UInt8]) -> Void
    ) -> String {
        let batchSize = 16_384
        var result = ""
        var bytes = [UInt8]()
        bytes.reserveCapacity(min(batchSize, columns * range.count))
        for index in range {
            let row = physicalRow(at: index)
            beginRow(index, row.joined, &bytes)
            row.project(length(row), into: &bytes)
            // Flush only between complete rows so UTF-8 stays intact even
            // when a long grapheme takes the batch past its target size.
            if bytes.count >= batchSize {
                if result.isEmpty {
                    // Use the same column limits as the projection. Only export
                    // includes cells hidden by a narrower alternate page.
                    let remaining = (index + 1)..<range.upperBound
                    // Measure in each buffer so this sizing pass needn't
                    // return an owned copy of every remaining row.
                    let cells = remaining.reduce(0) { sum, index in
                        if index < historyCount { return sum + length(retained[index]) }
                        return sum + length(lines[index - historyCount])
                    }
                    result.reserveCapacity(bytes.count + cells + cells / 8 + remaining.count + 1)
                }
                result += String(decoding: bytes, as: UTF8.self)
                bytes.removeAll(keepingCapacity: true)
            }
        }
        result += String(decoding: bytes, as: UTF8.self)
        return result
    }
}
