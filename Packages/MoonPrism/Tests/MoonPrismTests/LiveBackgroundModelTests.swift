// Copyright (c) 2027 James Lopez
// SPDX-License-Identifier: MPL-2.0

// A full rectangular row is a small oracle for the engine's sparse padding.
// Check each edit, including gaps that become text on a later write.
struct LiveBackgroundModelTests {
    private let csi = "\u{1b}["

    private struct Slot {
        var text = ""
        var color: LiveColor?
    }

    @Test(arguments: [1, 4096])
    func physicalEditsAgreeWithARectangularRow(step: Int) throws {
        let width = 11
        var session = try terminal(width, 1)
        var row = Array(repeating: Slot(), count: width)
        let commands = ["@", "P", "X", "K", "print"]
        let colors: [LiveColor?] = [nil, .indexed(1), .indexed(4)]
        for index in 0..<330 {
            let start = (index * 7) % width
            let count = 1 + index / width % 6
            let command = commands[index % commands.count]
            let color = colors[index % colors.count]
            let sgr = [49, 41, 44][index % colors.count]
            let edit = apply(command, start: start, count: count, color: color, to: &row)
            let input = Array("\(csi)\(start + 1)G\(csi)\(sgr)m\(edit)".utf8)
            for offset in stride(from: 0, to: input.count, by: step) {
                #expect(session.receive(input[offset...].prefix(step)).isEmpty)
            }
            try verify(session, row, after: index)
        }
    }

    private func apply(
        _ command: String, start: Int, count: Int, color: LiveColor?, to row: inout [Slot]
    ) -> String {
        let size = min(count, row.count - start)
        let blanks = Array(repeating: Slot(color: color), count: size)
        let span = start..<(start + size)
        switch command {
        case "@":
            row.insert(contentsOf: blanks, at: start)
            row.removeLast(size)
        case "P":
            row.removeSubrange(span)
            row.append(contentsOf: blanks)
        case "X": row.replaceSubrange(span, with: blanks)
        case "K":
            let tail = Array(repeating: Slot(color: color), count: row.count - start)
            row.replaceSubrange(start..., with: tail)
            return csi + "K"
        default:
            let text = count.isMultiple(of: 2) ? " " : "Z"
            row[start] = Slot(text: text, color: color)
            return text
        }
        return "\(csi)\(count)\(command)"
    }

    private func verify(_ session: LiveSession, _ row: [Slot], after index: Int) throws {
        let cells = session.viewport()[0]
        let length = (row.lastIndex { !$0.text.isEmpty } ?? -1) + 1
        let expected = row.prefix(length).map { $0.text.isEmpty ? " " : $0.text }.joined()
        try #require(cells.map(\.text) == row.map(\.text), "Edit \(index)")
        try #require(cells.map(\.style.background) == row.map(\.color), "Edit \(index)")
        try #require(session.viewportContent[0].count == length, "Edit \(index)")
        try #require(session.export() == (expected.isEmpty ? "" : expected + "\n"), "Edit \(index)")
        var paint = [LiveColor?](repeating: nil, count: row.count)
        for run in session.viewportBackgrounds {
            try #require(run.columns.lowerBound >= length && run.columns.upperBound <= row.count)
            for column in run.columns { paint[column] = run.color }
        }
        try #require(paint.dropFirst(length) == row.map(\.color).dropFirst(length), "Edit \(index)")
    }
}
