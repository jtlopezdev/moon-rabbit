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
    func kittyPreservesRawFragmentBytesAndDiscardsOnlyTheExcessUntilTermination() throws {
        var child = try shell()
        let start = osc + "99;"
        let body = "i=large:d=0;" + String(repeating: "0", count: 8_000)
        #expect(child.read(start + body).isEmpty)
        let effects = child.read(bel + osc + "2;recovered" + st)
        let prefix = Array(body.utf8.prefix(5_122))
        #expect(effects == [.report(.kittyNotification(prefix)), .title("recovered")])
        #expect(child.export() == "\n\n")
        let partial = Array(("i=x:d=0;" + String(repeating: "a", count: 5_113)).utf8) + [0xf0]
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

extension LiveParserReportTests {
    private func promptSession(rows: Int, limit: Int) throws -> LiveSession {
        let size = try #require(LiveSize(columns: 8, rows: rows))
        var session = LiveSession(size: size, historyLimit: limit)
        try #require(session.start() == true)
        return session
    }

    @Test(arguments: [0, 1, 20_000], [1, 2, 3])
    func bottomRowPromptsFollowTheirTerminatorsAcrossEverySplit(limit: Int, rows: Int) throws {
        let lead = String(repeating: "\r\n", count: rows - 1)
        let reports = [boundary("A"), boundary("A")]
        let reply = LiveEffect.reply(Array("\u{1b}[\(rows);1R".utf8))
        for end in [bel, st] {
            let prompt = osc + "133;A" + end
            let first = lead + prompt
            let second = first + "X" + prompt
            let completions = [first.utf8.count, second.utf8.count]
            let bytes = Array((second + prompt).utf8)
            for cut in 0...bytes.count {
                var child = try promptSession(rows: rows, limit: limit)
                let count = completions.filter { $0 <= cut }.count
                let context: Comment = "cut \(cut) of \(bytes.count)"
                let prefix = child.receive(bytes[..<cut])
                #expect(prefix == Array(reports.prefix(count)), context)
                #expect(child.historyCount == (count == 2 ? min(1, limit) : 0))
                #expect(child.scrolledBack == 0)
                let suffix = child.receive(bytes[cut...])
                #expect(suffix == Array(reports.dropFirst(count)), context)
                #expect(child.historyCount == min(1, limit) && child.scrolledBack == 0)
                #expect(child.read("\u{1b}[6n") == [reply])
                child.scroll(by: 1)
                #expect(child.scrolledBack == min(1, limit))
            }
        }
    }

    @Test(arguments: [0, 1, 20_000])
    func repaintFollowsThePromptAcrossATwoRowScroll(limit: Int) throws {
        var child = try promptSession(rows: 3, limit: limit)
        #expect(child.read("\r\n\r\n" + marker("A") + "X") == [boundary("A")])
        #expect(child.read("\u{1b}[2S\u{1b}[H").isEmpty)
        #expect(child.viewport()[0][0].text == "X")
        #expect(child.historyCount == min(2, limit))
        #expect(child.read(marker("A")).isEmpty)
        #expect(child.read("\u{1b}[6n") == [.reply(Array("\u{1b}[1;1R".utf8))])
    }

    @Test(arguments: [0, 1, 20_000])
    func sameRowPromptNeedsAnInterveningSubmission(limit: Int) throws {
        let prompt = marker("A")
        var repaint = try promptSession(rows: 1, limit: limit)
        #expect(repaint.read(prompt) == [boundary("A")])
        #expect(repaint.read(prompt).isEmpty)
        var submitted = try promptSession(rows: 1, limit: limit)
        #expect(submitted.read(prompt) == [boundary("A")])
        #expect(submitted.read(marker("C")).isEmpty)
        #expect(submitted.read(prompt) == [boundary("A")])
    }

    @Test
    func alternatePageIgnoresPromptsEvenAtTheBottom() throws {
        var child = try promptSession(rows: 1, limit: 1)
        #expect(child.read("\u{1b}[?1049h").isEmpty)
        #expect(child.alternate)
        #expect(child.read(marker("A") + "X" + marker("A") + marker("A")).isEmpty)
        #expect(child.read("\u{1b}[6n") == [.reply(Array("\u{1b}[1;2R".utf8))])
        #expect(child.historyCount == 0)
    }

    @Test(arguments: [1...2, 2...3])
    func partialScrollRegionsDoNotAdvanceThePromptRow(region: ClosedRange<Int>) throws {
        var child = try promptSession(rows: 3, limit: 1)
        let bottom = region.upperBound
        let margins = "\u{1b}[\(region.lowerBound);\(bottom)r"
        #expect(child.read(margins + "\u{1b}[\(bottom);1H").isEmpty)
        #expect(child.read(marker("A")) == [boundary("A")])
        #expect(child.read("X" + marker("A")).isEmpty)
        #expect(child.viewport()[bottom - 2][0].text == "X")
        #expect(child.historyCount == 0)
        #expect(child.read("\u{1b}[6n") == [.reply(Array("\u{1b}[\(bottom);1R".utf8))])
    }

    @Test(arguments: [1, 4], ["L", "M"])
    func lineEditsPreservePromptsOutsideTheEditedRows(row: Int, action: String) throws {
        var child = try promptSession(rows: 4, limit: 1)
        let place = "\u{1b}[\(row);1H"
        #expect(child.read(place + marker("A") + "$") == [boundary("A")])
        #expect(child.read("\u{1b}[1;3r\u{1b}[2;1H\u{1b}[\(action)").isEmpty)
        #expect(child.read(place + marker("A")).isEmpty)
    }

    @Test
    func promptScrollKeepsTheSavedViewportUntilItsOldestRowIsEvicted() throws {
        var parent = try promptSession(rows: 2, limit: 2)
        #expect(parent.read("A\r\nB\r\nC").isEmpty)
        parent.scroll(by: 1)
        let saved = parent.viewport()
        #expect(saved.map { $0[0].text } == ["A", "B"])
        var branch = parent
        #expect(branch.read(marker("A")) == [boundary("A")])
        #expect(branch.scrolledBack == 2 && branch.historyCount == 2)
        #expect(branch.viewport() == saved)
        #expect(branch.read("D" + marker("A")) == [boundary("A")])
        #expect(branch.scrolledBack == 2 && branch.historyCount == 2)
        #expect(branch.viewport().map { $0[0].text } == ["B", "C"])
        #expect(branch.read("\u{1b}[6n") == [.reply(Array("\u{1b}[2;1R".utf8))])
        #expect(parent.viewport() == saved)
        #expect(parent.scrolledBack == 1 && parent.historyCount == 1)
        #expect(parent.read("\u{1b}[6n") == [.reply(Array("\u{1b}[2;2R".utf8))])
    }
}
