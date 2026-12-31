// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import MoonPrism

@testable import MoonRabbit

struct TerminalCompletedCommandTests {
    @Test(arguments: ["D", "D;", "D;aid=main", "D;256", "D;-1", "D;+1", "D; 1", "D;1x", "D;١"])
    func unknownStatusesNeverBecomeFailures(completion: String) throws {
        var session = try commandSession()
        session.readCommand(mark("A;aid=main") + "$ command\r\n" + mark("C"))
        session.readCommand(mark(completion) + mark("C") + mark("D;7"))

        #expect(session.commands.last { $0.status != nil }?.row == nil)
    }

    @Test
    func onlyTheMatchingStartedCommandAcceptsCompletion() throws {
        var session = try commandSession()
        session.readCommand(mark("A;aid=outer") + "$ outer\r\n" + mark("C;aid=outer"))
        session.readCommand(mark("A;aid=inner") + "$ inner\r\n" + mark("D;17;aid=outer"))
        session.readCommand(mark("C;aid=outer") + mark("D;18;aid=outer"))
        #expect(session.commands.last { $0.status != nil }?.row == nil)

        session.readCommand(mark("C;aid=inner") + mark("C;aid=outer") + mark("D;19;aid=outer"))
        #expect(session.commands.last { $0.status != nil }?.row == nil)
        session.readCommand(mark("D;255;aid=inner") + mark("C") + mark("D;0;aid=inner"))
        #expect(session.commands.last { $0.status == 255 }?.row == 1)
        #expect(session.commands.last { $0.status == 0 }?.row == nil)
    }

    @Test
    func lateTaggedCompletionCannotClaimAnUntaggedPrompt() throws {
        var session = try commandSession()
        session.readCommand(mark("A;aid=outer") + "$ outer\r\n" + mark("C"))
        session.readCommand(mark("A") + "$ inner\r\n" + mark("C") + mark("D;17;aid=outer"))
        #expect(session.commands.last { $0.status != nil }?.row == nil)

        session.readCommand(mark("D;0"))
        #expect(session.commands.last { $0.status == 0 }?.row == 1)
    }

    @Test(arguments: ["A", "B", "P"])
    func shellIdentityCanArriveAfterThePromptOpens(action: String) throws {
        var session = try commandSession()
        session.readCommand(mark("A") + "prompt> \r" + mark("\(action);aid=main"))
        session.readCommand("prompt> command\r\n" + mark("C") + mark("D;17;aid=other"))
        #expect(session.commands.last { $0.status != nil }?.row == nil)

        session.readCommand(mark("D;0;aid=main"))
        #expect(session.commands.last { $0.status == 0 }?.row == 0)
    }

    @Test
    func newestFailureFollowsCommandOrderWhenTheCursorMovesUp() throws {
        var session = try commandSession()
        session.readCommand("heading\r\n\r\n" + mark("A") + "older" + mark("C") + mark("D;17"))
        session.readCommand("\u{1B}[H" + mark("A") + "newest" + mark("C") + mark("D;255"))

        #expect(session.commands.last { $0.status == 17 }?.row == 2)
        #expect(session.commands.last { $0.status == 255 }?.row == 0)
        #expect(
            session.commands.last { $0.status.map(TerminalHistory.isFailure) == true }?.row == 0)
    }

    @Test
    func anAbortedInputCannotAcquireACompletion() throws {
        var session = try commandSession()
        session.readCommand(mark("A;aid=main") + "$ canceled" + mark("B"))
        session.readCommand(mark("D;7;aid=main") + mark("C") + mark("D;17;aid=main"))
        #expect(session.commands.last { $0.status != nil }?.row == nil)

        session.readCommand("\r\n" + mark("A") + mark("D") + "$ command" + mark("C") + mark("D;1"))
        #expect(session.commands.last { $0.status == 1 }?.row == 1)
    }

    @Test
    func bothCompletionsSurviveWhenReflowMergesTheirPromptRows() throws {
        var session = try commandSession(20, 6)
        session.readCommand(mark("P") + "$ older" + mark("C") + mark("D;17"))
        session.readCommand(String(repeating: "o", count: 14) + "\u{1B}[1G")
        session.readCommand(mark("P") + "$ latest" + mark("C") + mark("D;255"))
        session.readCommand("\r\n" + mark("A") + "$ ready")
        #expect(session.commands.last { $0.status == 17 }?.row == 0)
        #expect(session.commands.last { $0.status == 255 }?.row == 1)

        _ = session.resize(try #require(LiveSize(columns: 40, rows: 6)))
        #expect(session.commands.last { $0.status == 17 }?.row == 0)
        #expect(session.commands.last { $0.status == 255 }?.row == 0)
        _ = session.resize(try #require(LiveSize(columns: 20, rows: 6)))
        #expect(session.commands.last { $0.status == 17 }?.row == 0)
        #expect(session.commands.last { $0.status == 255 }?.row == 1)
    }

    @Test
    func newSecondaryPromptReplacesTheCommandAtTheSamePosition() throws {
        var session = try commandSession()
        session.readCommand(mark("N;k=s") + "$ failure" + mark("C") + mark("D;17"))
        session.readCommand("\r" + mark("N;k=s") + "$ success" + mark("C") + mark("D;0"))

        #expect(
            session.commands.last { $0.status.map(TerminalHistory.isFailure) == true }?.row == nil)
        #expect(session.commands.last { $0.status == 0 }?.row == 0)
    }

    @Test(arguments: [false, true])
    func lineDeletionDiscardsTheCommandAnchor(completed: Bool) throws {
        var session = try commandSession(40, 8)
        session.readCommand("\u{1B}[2;7r\u{1B}[7;4H")
        session.readCommand(mark("P") + "$ failure" + mark("C"))
        if completed { session.readCommand(mark("D;17")) }
        let originalRow = session.commands.last { $0.status == 17 }?.row
        #expect(originalRow == (completed ? 6 : nil))

        session.readCommand("\u{1B}[7;4H\u{1B}[1M" + mark("D;17"))
        #expect(session.commands.last { $0.status != nil }?.row == nil)
    }

    @Test
    func newPromptStartsNormallyAtADeletedPendingPromptPosition() throws {
        var session = try commandSession(40, 8)
        session.readCommand("\u{1B}[2;7r\u{1B}[7;4H")
        session.readCommand(mark("P") + "$ pending" + mark("B"))
        session.readCommand("\u{1B}[7;4H\u{1B}[1M")
        session.readCommand(mark("P") + "$ new" + mark("C") + mark("D;17"))

        #expect(session.commands.last { $0.status == 17 }?.row == 6)
    }

    @Test
    func deletingCellsChecksTheActiveGroupWhenAPromptSharesItsRow() throws {
        var session = try commandSession(40, 8)
        session.readCommand("\u{1B}[2;7r\u{1B}[7;1H")
        session.readCommand(mark("P") + "old" + mark("C") + mark("D;17"))
        session.readCommand("\u{1B}[7;4H" + mark("P") + "$ active" + mark("C"))
        session.readCommand("\u{1B}[7;4H\u{1B}[27P" + mark("D;255"))

        #expect(session.commands.last { $0.status == 17 }?.row == 6)
        #expect(session.commands.last { $0.status == 255 }?.row == nil)
    }

    @Test
    func completionMovesWithItsPromptAndDisappearsWhenItIsEvicted() throws {
        var session = try commandSession(40, 6, history: 16)
        session.readCommand(String(repeating: "long wrapped line ", count: 4) + "\r\n")
        session.readCommand(mark("A") + "$ command\r\n" + mark("C") + "output\r\n")
        #expect(session.commands.last { $0.status != nil }?.row == nil)
        _ = session.resize(try #require(LiveSize(columns: 20, rows: 6)))
        session.readCommand(mark("D;17"))
        #expect(session.commands.last { $0.status == 17 }?.row == 4)
        _ = session.resize(try #require(LiveSize(columns: 40, rows: 6)))
        #expect(session.commands.last { $0.status == 17 }?.row == 2)

        session.readCommand(String(repeating: "plain output\r\n", count: 40))
        #expect(session.commands.last { $0.status == 17 }?.row == nil)
    }

    func mark(_ body: String) -> String {
        "\u{1B}]133;\(body)\u{7}"
    }
}

extension TerminalCompletedCommandTests {
    @Test
    func fishPromptAndCommandMetadataPreserveTheExitStatus() throws {
        var session = try commandSession()
        session.readCommand(mark("A;click_events=1") + "fish> " + mark("B") + "false\r\n")
        session.readCommand(mark("C;cmdline_url=false") + mark("D;1"))
        #expect(
            session.commands.last { $0.status.map(TerminalHistory.isFailure) == true }?.row == 0)
    }
}

func commandSession(_ columns: Int = 80, _ rows: Int = 24, history: Int = 2000) throws
    -> LiveSession
{
    var session = LiveSession(
        size: try #require(LiveSize(columns: columns, rows: rows)), historyLimit: history)
    try #require(session.start() == true)
    return session
}

extension LiveSession {
    mutating func readCommand(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let bytes = Array(text.utf8)
        var single = self
        let expected = receive(bytes[...])
        let effects = bytes.flatMap { single.receive([$0][...]) }
        #expect(expected == effects, sourceLocation: sourceLocation)
        #expect(single.commands == commands, sourceLocation: sourceLocation)
    }
}
