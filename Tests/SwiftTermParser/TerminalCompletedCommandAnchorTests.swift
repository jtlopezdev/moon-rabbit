import Testing

@testable import SwiftTerm

extension TerminalCompletedCommandTests {
    @Test(arguments: [
        ("\u{1B}[4G\u{1B}[5P", UInt8(17), UInt8(255), 13),
        ("\u{1B}[17G\u{1B}[5@", UInt8(255), UInt8(17), 3),
    ])
    func columnEditsRetainOnlyCompletionsWhoseCellsSurvive(
        edit: String, discarded: UInt8, kept: UInt8, survivingColumn: Int
    ) {
        let delegate = HistoryTerminalDelegate()
        let terminal = Terminal(delegate: delegate, options: TerminalOptions(cols: 20, rows: 6))
        terminal.feed(text: "\u{1B}[4G" + mark("P") + "one" + mark("C") + mark("D;17"))
        terminal.feed(text: "\u{1B}[19G" + mark("P") + "x" + mark("C") + mark("D;255"))
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == discarded }) == 0)
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == kept }) == 0)

        terminal.feed(text: edit)
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == discarded }) == nil)
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == kept }) == 0)
        let columns = terminal.buffer.lines[0].semanticCommandCompletions.map(\.column)
        #expect(columns == [survivingColumn])
    }

    @Test
    func narrowingTheCursorRowDiscardsTruncatedCommandAnchors() {
        let delegate = HistoryTerminalDelegate()
        let terminal = Terminal(delegate: delegate, options: TerminalOptions(cols: 20, rows: 6))
        terminal.feed(text: mark("P") + "kept" + mark("C") + mark("D;17"))
        terminal.feed(text: "\u{1B}[19G" + mark("P") + "x" + mark("C") + mark("D;255"))
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 255 }) == 0)

        // SwiftTerm truncates a row containing the cursor instead of reflowing it.
        terminal.resize(cols: 12, rows: 6)
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 255 }) == nil)
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 17 }) == 0)
    }

    @Test(arguments: [
        (4, "\u{1B}[4G\u{1B}[5P", 3, [3]),
        (19, "\u{1B}[17G\u{1B}[5@", 19, [8]),
        (19, nil as String?, 11, [8]),
        (19, "\u{1B}[4G\u{1B}[5P", 13, [3, 13]),
    ])
    func runningCommandsOnlyCompleteAtSurvivingOpeningCells(
        start: Int, edit: String?, promptColumn: Int, completionColumns: [Int]
    ) {
        let delegate = HistoryTerminalDelegate()
        let terminal = Terminal(delegate: delegate, options: TerminalOptions(cols: 20, rows: 6))
        terminal.feed(text: "\u{1B}[9G" + mark("P") + "old" + mark("C") + mark("D;17"))
        terminal.feed(text: "\u{1B}[\(start)G" + mark("P") + "x" + mark("C"))
        #expect(terminal.activeSemanticPromptOrigin == Position(col: start - 1, row: 0))

        if let edit { terminal.feed(text: edit) } else { terminal.resize(cols: 12, rows: 6) }
        #expect(terminal.activeSemanticPromptOrigin == Position(col: promptColumn, row: 0))
        terminal.feed(text: mark("D;255"))

        let completions = terminal.buffer.lines[0].semanticCommandCompletions
        #expect(completions.map(\.column) == completionColumns)
        #expect(completions.first?.exitStatus == 17)
    }

    @Test(arguments: ["A", "P"], ["\u{1B}[20P", nil] as [String?])
    func primaryRedrawRestoresHistoryAfterTheOpeningCellIsLost(redraw: String, deletion: String?) {
        let delegate = HistoryTerminalDelegate()
        let terminal = Terminal(delegate: delegate, options: TerminalOptions(cols: 20, rows: 6))
        terminal.feed(text: "\u{1B}[19G" + mark("P;aid=initial") + "x" + mark("B"))
        let group = terminal.buffer.activeSemanticGroupID
        #expect(terminal.activeSemanticPromptOrigin == Position(col: 18, row: 0))

        if let deletion {
            terminal.feed(text: "\r" + deletion)
        } else {
            terminal.resize(cols: 12, rows: 6)
        }
        let clampedColumn = deletion == nil ? 11 : 0
        #expect(terminal.activeSemanticPromptOrigin == Position(col: clampedColumn, row: 0))

        terminal.feed(text: "\r" + mark("\(redraw);aid=live") + "new> " + mark("B"))
        #expect(terminal.buffer.activeSemanticGroupID == group)
        #expect(terminal.activeSemanticPromptOrigin == Position(col: 0, row: 0))
        terminal.feed(text: "command" + mark("C") + mark("D;255;aid=initial"))
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { _ in true }) == nil)
        terminal.feed(text: mark("D;17;aid=live"))
        #expect(terminal.buffer.lastSemanticCommandRow(matching: { $0 == 17 }) == 0)
    }

    @Test
    func recordingACompletionKeepsAnOccupiedCell() {
        let delegate = HistoryTerminalDelegate()
        let terminal = Terminal(delegate: delegate)
        terminal.feed(text: mark("P") + "one" + mark("C") + mark("D;17"))
        let line = terminal.buffer.lines[0]
        line.recordSemanticExitStatus(255, group: terminal.buffer.activeSemanticGroupID)
        #expect(line.semanticCommandCompletions.map(\.exitStatus) == [17])
    }
}
