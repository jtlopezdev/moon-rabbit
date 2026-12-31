// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import MoonPrism

@testable import MoonRabbit

extension TerminalCompletedCommandTests {
    @Test(arguments: [
        ("\u{1B}[4G\u{1B}[5P", UInt8(17), UInt8(255), 13),
        ("\u{1B}[17G\u{1B}[5@", UInt8(255), UInt8(17), 3),
    ])
    func columnEditsRetainOnlyCompletionsWhoseCellsSurvive(
        edit: String, discarded: UInt8, kept: UInt8, survivingColumn: Int
    ) throws {
        var session = try commandSession(20, 6)
        session.readCommand("\u{1B}[4G" + mark("P") + "one" + mark("C") + mark("D;17"))
        session.readCommand("\u{1B}[19G" + mark("P") + "x" + mark("C") + mark("D;255"))
        #expect(session.commands.compactMap(\.status) == [17, 255])

        session.readCommand(edit)
        let commands = session.commands
        #expect(!commands.contains { $0.status == discarded })
        #expect(commands.compactMap(\.status) == [kept])
        #expect(commands.map(\.column) == [survivingColumn])
        #expect(commands.map(\.row) == [0])
    }

    @Test
    func narrowingTheCursorRowReflowsBothCommandAnchors() throws {
        var session = try commandSession(20, 6)
        session.readCommand(mark("P") + "kept" + mark("C") + mark("D;17"))
        session.readCommand("\u{1B}[19G" + mark("P") + "x" + mark("C") + mark("D;255"))
        #expect(session.commands.map(\.row) == [0, 0])
        _ = session.resize(try #require(LiveSize(columns: 12, rows: 6)))
        #expect(session.commands.compactMap(\.status) == [17, 255])
        #expect(session.commands.map(\.row) == [0, 1])
        #expect(session.commands.map(\.column) == [0, 6])
        #expect(session.viewport()[1][6].text == "x")
    }

    @Test(arguments: [
        (4, "\u{1B}[4G\u{1B}[5P", [3]),
        (19, "\u{1B}[17G\u{1B}[5@", [8]),
        (19, nil as String?, [8, 6]),
        (19, "\u{1B}[4G\u{1B}[5P", [3, 13]),
    ])
    func runningCommandsOnlyCompleteAtSurvivingOpeningCells(
        start: Int, edit: String?, completionColumns: [Int]
    ) throws {
        var session = try commandSession(20, 6)
        session.readCommand("\u{1B}[9G" + mark("P") + "old" + mark("C") + mark("D;17"))
        session.readCommand("\u{1B}[\(start)G" + mark("P") + "x" + mark("C"))
        #expect(session.commands.last?.column == start - 1)
        if let edit {
            session.readCommand(edit)
        } else {
            _ = session.resize(try #require(LiveSize(columns: 12, rows: 6)))
        }
        session.readCommand(mark("D;255"))
        #expect(session.commands.map(\.column) == completionColumns)
        #expect(
            session.commands.compactMap(\.status)
                == (completionColumns.count == 1 ? [17] : [17, 255]))
    }

    @Test(arguments: ["A", "P"], ["\u{1B}[20P", nil] as [String?])
    func primaryRedrawReplacesTheOldCommandIdentity(redraw: String, deletion: String?) throws {
        var session = try commandSession(20, 6)
        session.readCommand("\u{1B}[19G" + mark("P;aid=initial") + "x" + mark("B"))
        #expect(session.commands.last?.column == 18)
        if let deletion {
            session.readCommand("\r" + deletion)
            #expect(session.commands.isEmpty)
        } else {
            _ = session.resize(try #require(LiveSize(columns: 12, rows: 6)))
            #expect(session.commands.last?.column == 6)
        }
        session.readCommand("\r" + mark("\(redraw);aid=live") + "new> " + mark("B"))
        let row = deletion == nil ? 1 : 0
        #expect(session.commands.last?.column == 0)
        #expect(session.commands.last?.row == row)
        session.readCommand("command" + mark("C") + mark("D;255;aid=initial"))
        #expect(session.commands.compactMap(\.status).isEmpty)
        session.readCommand(mark("D;17;aid=live"))
        #expect(session.commands.compactMap(\.status) == [17])
        #expect(session.commands.last?.row == row)
    }

    @Test
    func recordingACompletionKeepsAnOccupiedCell() throws {
        var session = try commandSession()
        session.readCommand(mark("P") + "one" + mark("C") + mark("D;17"))
        let completed = session.commands
        session.readCommand(mark("D;255"))
        #expect(session.commands == completed)
        #expect(session.commands.compactMap(\.status) == [17])
    }
}
