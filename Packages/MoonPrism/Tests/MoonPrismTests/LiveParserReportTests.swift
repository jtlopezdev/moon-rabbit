// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

struct LiveParserReportTests {
    private let osc = "\u{1b}]"
    private let bel = "\u{7}"
    private let st = "\u{1b}\\"

    private func shell() throws -> LiveSession {
        var shell = LiveSession(size: try #require(LiveSize(columns: 5, rows: 2)))
        try #require(shell.start() == true)
        return shell
    }

    @Test
    func repliesMatchEachProgramProbeEvenAcrossSplitTerminators() throws {
        let query = osc + "7501;?"
        let stream = Array((query + bel + query + st + query + st).utf8)
        let reply = LiveEffect.reply(Array((query + st).utf8))
        let expected = [LiveEffect.reply(Array((query + bel).utf8)), reply, reply]
        let parent = try shell()
        for boundary in 0...stream.count {
            var branch = parent
            let first = branch.receive(stream[..<boundary])
            let last = branch.receive(stream[boundary...])
            #expect(first + last == expected)
            #expect(branch.export() == "\n\n")
        }
        var rejected = parent
        #expect(rejected.read(osc + "07501;?" + bel + query + "\u{1b}!" + st).isEmpty)
        #expect(rejected.read(query + "\u{1b}").isEmpty)
        #expect(rejected.end(.exited(0)) == true)
    }

    @Test
    func statusWhitespaceAndLengthAreSpecificToTheExactCommand() throws {
        var child = try shell()
        let body = "\tstate\n=\u{b}done\u{c}:\rid=job"
        let exact = String(repeating: "x", count: 4_087)
        for value in [body, exact] {
            let effects = child.read(osc + "7501;" + value + st)
            #expect(effects == [.report(code: 7501, text: value)])
        }
        for rejected in [
            "7501;" + exact + "x", "07501;" + body, "7501;?\0", "7501;?\u{80}",
            "7501;?\u{8}", "2;" + body, "9;" + body, "133;A\t", "7501;?\u{7f}",
        ] {
            #expect(child.read(osc + rejected + bel).isEmpty)
        }
        #expect(child.export() == "\n\n")
    }

    @Test
    func oversizedKittyFragmentStillReachesThePendingAssembly() throws {
        var child = try shell()
        let body = "i=large:d=0;" + String(repeating: "0", count: 8_000)
        #expect(child.read(osc + "99;" + body).isEmpty)
        let effects = child.read(bel + osc + "2;recovered" + st)
        let prefix = Array(body.utf8.prefix(5_122))
        #expect(effects == [.report(.kittyNotification(prefix)), .title("recovered")])
        #expect(child.export() == "\n\n")
    }

    @Test
    func kittyPreservesRawFragmentBytesAndDiscardsTheTailUntilTermination() throws {
        var child = try shell()
        let start = osc + "99;"
        let body = Array(("i=x:d=0;" + String(repeating: "a", count: 5_113)).utf8)
        let partial = body + [0xf0]
        #expect(partial.count == 5_122)
        #expect(child.read(start).isEmpty)
        #expect(child.receive(partial[...]).isEmpty)
        #expect(child.receive([0x9f, 0x90, 0x87, 27]).isEmpty)
        #expect(child.read("\\") == [.report(.kittyNotification(partial))])
        let short = Array("i=x;".utf8) + [0x90, 0x87]
        #expect(child.read(start).isEmpty)
        #expect(child.receive((short + [7])[...]) == [.report(.kittyNotification(short))])
        #expect(child.export() == "\n\n")
    }

    @Test
    func cancelledAndBrokenKittyFramesCannotRetypeTheNextCommand() throws {
        var child = try shell()
        let invalid = ["\u{18}", "\u{1a}", "\u{1b}[2J" + bel, osc + "2;inner" + bel + st]
        for ending in invalid {
            #expect(child.read(osc + "99;i=x;partial" + ending).isEmpty)
            #expect(child.read(osc + "0;ready" + bel) == [.title("ready")])
        }
        #expect(child.export() == "\n\n")
    }

    private func marker(_ text: String) -> String { osc + "133;" + text + bel }
    private func boundary(_ text: String) -> LiveEffect { .report(code: 133, text: text) }

    @Test
    func onlyFreshPrimaryPromptsClearTheActiveProgram() throws {
        var child = try shell()
        #expect(child.read(marker("A")) == [boundary("A")])
        for repaint in ["A", "B", "A;k=i", "I", "A;k=r", "A;k=s", "A;k=c", "A"] {
            #expect(child.read(marker(repaint)).isEmpty)
        }
        let events = child.read(marker("C") + marker("A") + marker("D;0") + marker("A"))
        #expect(events == [boundary("A"), boundary("A")])
        #expect(child.read("\u{1b}[?1049h" + marker("A") + "\u{1b}[?1049l").isEmpty)
        #expect(child.read(marker("A")) == [boundary("A")])
        #expect(child.read("text" + marker("A")) == [boundary("A")])
        #expect(child.cursor?.row == 1 && child.cursor?.column == 0)
        #expect(child.read("X" + marker("A")) == [boundary("A")])
        #expect(child.historyCount == 1)
    }

    @Test
    func onlyValidPromptOptionsCanCauseABoundary() throws {
        var child = try shell()
        _ = child.read("a")
        for invalid in [
            "", "AA", "A;k=unknown", "A;cl=0", "A;click_events=3", "A;special_key=2",
            "A;k=;k=i", "Q", "A;k=r", "N;k=r",
        ] {
            #expect(child.read(marker(invalid)).isEmpty)
        }
        #expect(child.cursor?.column == 1)
        let valid = "A;cl=line;click_events=1;special_key=0;aid=1;future=value;k=s"
        #expect(child.read(marker(valid)) == [boundary(valid)])
        #expect(child.cursor?.column == 0)
        #expect(child.read("ab" + marker("L")).isEmpty)
        #expect(child.cursor?.column == 0)
    }

    @Test
    func unrelatedMarksDoNotInventAnActivePrompt() throws {
        var child = try shell()
        #expect(child.read(marker("N") + marker("A")).isEmpty)
        #expect(child.read(marker("P;k=r") + marker("A;k=s")).isEmpty)
        #expect(child.read(marker("C") + marker("P;k=i") + marker("B") + marker("A")).isEmpty)
        #expect(child.read("\u{1b}c" + marker("A;k=c") + marker("A")) == [.reset, boundary("A")])
        #expect(child.read("X" + marker("N;k=c")).isEmpty)
        #expect(child.cursor?.column == 0)
    }
}
