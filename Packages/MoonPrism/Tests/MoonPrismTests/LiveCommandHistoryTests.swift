// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveCommandHistoryTests {
    let escape = "\u{1b}"
    func mark(_ body: String) -> String { "\u{1b}]133;\(body)\u{7}" }

    @Test
    func eachPartitionYieldsTheSameCompletedRows() throws {
        let start = try terminal(8, 3)
        let input = mark("A;aid=x") + "$ test\r\n" + mark("C") + "one\r\n\r\n"
        let bytes = Array((input + mark("D;17;aid=x") + mark("A")).utf8)
        for cut in 0...bytes.count {
            let result = start.replay([
                .output(Array(bytes[..<cut])), .output(Array(bytes[cut...])),
            ])
            let commands = result.state.commands
            #expect(commands.map(\.row) == [0, 3])
            #expect(commands.map(\.status) == [17, nil])
            #expect(commands.first?.outputRows == 1..<3)
            #expect(start.commands.isEmpty)
        }
    }

    @Test(arguments: ["D", "D;", "D;256", "D;-1", "D;+1", "D; 9", "D;١", "D;12x"])
    func unknownStatusStillClosesThePendingCommand(end: String) throws {
        var session = try terminal(12, 2)
        session.read(mark("P") + "hi" + mark("C") + mark(end) + mark("D;1"))
        #expect(session.commands.count == 1)
        #expect(session.commands.first?.status == nil)
    }

    @Test
    func statusMustBelongToTheSameStartedCommand() throws {
        var session = try terminal(12, 3)
        session.read(mark("A") + "bad" + mark("B") + mark("D;3") + mark("C") + mark("D;1"))
        session.read(mark("A") + "new\r" + mark("P;aid=s") + "ok" + mark("C;aid=other"))
        session.read(mark("D;4;aid=other") + mark("C") + mark("D;9;aid=other"))
        #expect(session.commands.compactMap(\.status).isEmpty)
        session.read(mark("D;0;aid=s") + mark("D;5"))
        #expect(session.commands.compactMap(\.status) == [0])
    }

    @Test
    func movesByCellAndDiscardsOnlyTheLostAnchor() throws {
        var session = try terminal(8, 3)
        session.read(mark("P") + "abc" + mark("C") + mark("D;0"))
        session.read(mark("P") + "def" + mark("C"))
        session.read("\r\u{1b}[2P" + mark("D;255"))
        #expect(session.commands.map(\.column) == [1])
        #expect(session.commands.first?.status == 255)
        session.read("\r\u{1b}[7@")
        #expect(session.commands.isEmpty)
    }

    @Test
    func historyFollowsReflowEvictionAndReset() throws {
        var session = try terminal(8, 2, history: 2)
        session.read("012345" + mark("P") + "é" + mark("C") + mark("D;1") + "\r\n")
        _ = session.resize(try liveSize(4, 2))
        #expect(session.commands.first?.row == 1)
        #expect(session.commands.first?.column == 2)
        session.read("\u{1b}[?1049h" + mark("A"))
        #expect(session.commands.isEmpty)
        session.read("\u{1b}[?1049l")
        _ = session.resize(try liveSize(8, 2))
        #expect(session.commands.first?.column == 6)
        session.read("\r\n\r\n\r\n")
        #expect(session.commands.isEmpty)
        session.read(mark("A") + "ready" + escape + "c")
        #expect(session.commands.isEmpty)
    }

    @Test
    func zshPromptSurvivesEraseAndRedrawOnEitherSideOfACommand() throws {
        var session = try terminal(80, 3)
        let prompt =
            mark("P;k=i;aid=37199")
            + "\r\u{1b}[0m\u{1b}[27m\u{1b}[24m\u{1b}[Jhistory> \u{1b}[K"
        session.read(prompt + "false\r\n" + mark("C;aid=37199"))
        session.read("result\r\n" + mark("D;1;aid=37199") + prompt)
        #expect(session.hasPrompt)
        #expect(session.commands.map(\.status) == [1, nil])
        #expect(session.commands.map(\.completed) == [true, false])
        #expect(session.commands.first?.outputRows == 1..<2)
        session.read("\u{1b}[?1049h" + mark("D;1"))
        #expect(!session.hasPrompt)
        session.read("\u{1b}[?1049l")
        #expect(session.hasPrompt)
        session.read(escape + "c")
        #expect(!session.hasPrompt)
    }

    @Test
    func completionCanUpdateRetainedRowsButCannotBringThemBack() throws {
        var session = try terminal(8, 3, history: 16)
        session.read(mark("A") + mark("B;aid=x") + "failed\r\n" + mark("C;aid=x"))
        session.read(String(repeating: "line\r\n", count: 12))
        #expect(session.hasPrompt)
        let before = session
        session.read(mark("D;17;aid=x"))
        #expect(session.commands.first?.outputRows == 1..<13)
        #expect(session.commands.first?.status == 17)
        #expect(before.commands.first?.completed == false)
        session.clearHistory()
        session.read(mark("D;2;aid=x"))
        #expect(!session.hasPrompt)
        #expect(session.commands.isEmpty)
    }

    @Test
    func erasingACompletedPromptLeavesNoStaleFailure() throws {
        var session = try terminal(10, 2)
        session.read(mark("P") + "first" + mark("C") + mark("D;5"))
        #expect(session.commands.first?.status == 5)
        session.read("\r\u{1b}[K")
        #expect(session.commands.isEmpty)
        #expect(!session.hasPrompt)
    }

    @Test(arguments: [("click_events=1", "\u{1b}[<0;2;1M"), ("cl=line", "\u{1b}[D\u{1b}[D")])
    func clicksOnlyTargetTheCurrentEditableLine(mode: String, bytes: String) throws {
        let parent = try terminal(8, 3)
        let input = Array((mark("A;" + mode) + ">" + mark("B") + "hi").utf8)
        let click = LiveInput.promptClick(column: 1, row: 0)
        for cut in 0...input.count {
            let run = parent.replay([
                .output(Array(input[..<cut])), .output(Array(input[cut...])),
                .promptClick(column: 1, row: 1, admitted: true), .input(click, admitted: false),
                .input(click, admitted: true), .output(Array(mark("C").utf8)),
                .input(click, admitted: true),
            ])
            let press = LiveEffect.input(Array(bytes.utf8))
            #expect(run.effects[2...] == [[], [press], [press], [], []])
            #expect(run.state.cursor?.column == 3)
        }
    }

    @Test
    func movementRequiresAnOptInAndSingleWidthCells() throws {
        var session = try terminal(10, 3)
        let click = LiveInput.promptClick(column: 1, row: 0)
        session.read(mark("A") + ">" + mark("B") + "hi")
        #expect(session.encode(click).isEmpty)
        session.read("\r" + mark("P;cl=line") + ">" + mark("B") + "天")
        #expect(session.encode(click).isEmpty)
        session.read("\r" + mark("P;cl=line") + ">" + mark("B") + "abc\u{1b}[?1h\u{1b}[2G")
        #expect(session.encode(.promptClick(column: 3, row: 0)) == Array("\u{1b}OC\u{1b}OC".utf8))
        #expect(session.encode(.promptClick(column: 0, row: 0)).isEmpty)
        #expect(session.encode(.promptClick(column: .max, row: 0)).isEmpty)
        session.read(escape + "[?1049h")
        #expect(session.encode(click).isEmpty)
        _ = session.close()
        #expect(session.encode(click).isEmpty)
    }
}
