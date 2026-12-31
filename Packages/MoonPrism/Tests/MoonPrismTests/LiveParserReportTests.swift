// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveParserReportTests {
    private let osc = "\u{1b}]"
    private let bel = "\u{7}"
    private let st = "\u{1b}\\"

    @Test
    func repliesMatchEachProgramProbeEvenAcrossSplitTerminators() throws {
        let query = osc + "7501;?"
        let stream = Array((query + bel + query + st + query + st).utf8)
        let reply = LiveEffect.reply(query + st)
        let expected = [LiveEffect.reply(query + bel), reply, reply]
        let parent = try terminal(5, 2)
        for boundary in 0...stream.count {
            var branch = parent
            let first = branch.receive(stream[..<boundary])
            let last = branch.receive(stream[boundary...])
            #expect(first + last == expected)
            #expect(branch.export() == "\n\n")
        }
        var rejected = parent
        rejected.expectOutput(osc + "07501;?" + bel + query + "\u{1b}!" + st)
        rejected.expectOutput(query + "\u{1b}")
        #expect(rejected.end(.exited(0)) == true)
    }

    @Test
    func statusWhitespaceAndLengthAreSpecificToTheExactCommand() throws {
        var child = try terminal(5, 2)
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
            child.expectOutput(osc + rejected + bel)
        }
        #expect(child.export() == "\n\n")
    }

    @Test
    func kittyPreservesRawFragmentBytesAndDiscardsOnlyTheExcessUntilTermination() throws {
        var child = try terminal(5, 2)
        let start = osc + "99;"
        let body = "i=large:d=0;" + String(repeating: "0", count: 8_000)
        child.expectOutput(start + body)
        let effects = child.read(bel + osc + "2;recovered" + st)
        let prefix = Array(body.utf8.prefix(5_122))
        #expect(effects == [.report(.kittyNotification(prefix)), .title("recovered")])
        #expect(child.export() == "\n\n")
        let partial = Array(("i=x:d=0;" + String(repeating: "a", count: 5_113)).utf8) + [0xf0]
        #expect(partial.count == 5_122)
        child.expectOutput(start)
        #expect(child.receive(partial[...]).isEmpty)
        #expect(child.receive([0x9f, 0x90, 0x87, 27]).isEmpty)
        child.expectOutput("\\", effects: [.report(.kittyNotification(partial))])
        let short = Array("i=x;".utf8) + [0x90, 0x87]
        child.expectOutput(start)
        #expect(child.receive((short + [7])[...]) == [.report(.kittyNotification(short))])
        #expect(child.export() == "\n\n")
    }

    @Test
    func cancelledAndBrokenKittyFramesCannotRetypeTheNextCommand() throws {
        var child = try terminal(5, 2)
        let invalid = ["\u{18}", "\u{1a}", "\u{1b}[2J" + bel, osc + "2;inner" + bel + st]
        for ending in invalid {
            child.expectOutput(osc + "99;i=x;partial" + ending)
            child.expectOutput(osc + "0;ready" + bel, effects: [.title("ready")])
        }
        #expect(child.export() == "\n\n")
    }

    private func marker(_ text: String) -> String { osc + "133;" + text + bel }
    private func boundary(_ text: String) -> LiveEffect { .report(code: 133, text: text) }

    @Test
    func onlyFreshPrimaryPromptsClearTheActiveProgram() throws {
        var child = try terminal(5, 2)
        child.expectOutput(marker("A"), effects: [boundary("A")])
        for repaint in ["A", "B", "A;k=i", "I", "A;k=r", "A;k=s", "A;k=c", "A"] {
            child.expectOutput(marker(repaint))
        }
        let events = child.read(marker("C") + marker("A") + marker("D;0") + marker("A"))
        #expect(events == [boundary("A"), boundary("A")])
        child.expectOutput("\u{1b}[?1049h" + marker("A") + "\u{1b}[?1049l")
        child.expectOutput(marker("A"), effects: [boundary("A")])
        child.expectOutput("text" + marker("A"), effects: [boundary("A")])
        #expect(child.cursor?.row == 1 && child.cursor?.column == 0)
        child.expectOutput("X" + marker("A"), effects: [boundary("A")])
        #expect(child.historyCount == 1)
    }

    @Test
    func onlyValidPromptOptionsCanCauseABoundary() throws {
        var child = try terminal(5, 2, showing: "a")
        for invalid in [
            "", "AA", "A;k=unknown", "A;cl=0", "A;click_events=3", "A;special_key=2",
            "A;k=;k=i", "Q", "A;k=r", "N;k=r",
        ] {
            child.expectOutput(marker(invalid))
        }
        #expect(child.cursor?.column == 1)
        let valid = "A;cl=line;click_events=1;special_key=0;aid=1;future=value;k=s"
        child.expectOutput(marker(valid), effects: [boundary(valid)])
        #expect(child.cursor?.column == 0)
        child.expectOutput("ab" + marker("L"))
        #expect(child.cursor?.column == 0)
    }

    @Test
    func unrelatedMarksDoNotInventAnActivePrompt() throws {
        var child = try terminal(5, 2, showing: marker("N") + marker("A"))
        child.expectOutput(marker("P;k=r") + marker("A;k=s"))
        child.expectOutput(marker("C") + marker("P;k=i") + marker("B") + marker("A"))
        child.expectOutput(
            "\u{1b}c" + marker("A;k=c") + marker("A"), effects: [.reset, boundary("A")])
        child.expectOutput("X" + marker("N;k=c"))
        #expect(child.cursor?.column == 0)
    }
}

extension LiveParserReportTests {

    @Test(arguments: [0, 1, 20_000], [1, 2, 3])
    func bottomRowPromptsFollowTheirTerminatorsAcrossEverySplit(limit: Int, rows: Int) throws {
        let lead = String(repeating: "\r\n", count: rows - 1)
        let reports = [boundary("A"), boundary("A")]
        let reply = LiveEffect.reply("\u{1b}[\(rows);1R")
        for end in [bel, st] {
            let prompt = osc + "133;A" + end
            let first = lead + prompt
            let second = first + "X" + prompt
            let completions = [first.utf8.count, second.utf8.count]
            let bytes = Array((second + prompt).utf8)
            for cut in 0...bytes.count {
                var child = try terminal(8, rows, history: limit)
                let count = completions.filter { $0 <= cut }.count
                let context: Comment = "cut \(cut) of \(bytes.count)"
                let prefix = child.receive(bytes[..<cut])
                #expect(prefix == Array(reports.prefix(count)), context)
                #expect(child.historyCount == (count == 2 ? min(1, limit) : 0))
                #expect(child.scrolledBack == 0)
                let suffix = child.receive(bytes[cut...])
                #expect(suffix == Array(reports.dropFirst(count)), context)
                #expect(child.historyCount == min(1, limit) && child.scrolledBack == 0)
                child.expectOutput("\u{1b}[6n", effects: [reply])
                child.scroll(by: 1)
                #expect(child.scrolledBack == min(1, limit))
            }
        }
    }

    @Test(arguments: [0, 1, 20_000])
    func repaintFollowsThePromptAcrossATwoRowScroll(limit: Int) throws {
        var child = try terminal(8, 3, history: limit)
        child.expectOutput("\r\n\r\n" + marker("A") + "X", effects: [boundary("A")])
        child.expectOutput("\u{1b}[2S\u{1b}[H")
        #expect(child.viewport()[0][0].text == "X")
        #expect(child.historyCount == min(2, limit))
        child.expectOutput(marker("A"))
        child.expectOutput("\u{1b}[6n", effects: [.reply("\u{1b}[1;1R")])
    }

    @Test(arguments: [0, 1, 20_000])
    func sameRowPromptNeedsAnInterveningSubmission(limit: Int) throws {
        let prompt = marker("A")
        var repaint = try terminal(8, 1, history: limit)
        repaint.expectOutput(prompt, effects: [boundary("A")])
        repaint.expectOutput(prompt)
        var submitted = try terminal(8, 1, history: limit)
        submitted.expectOutput(prompt, effects: [boundary("A")])
        submitted.expectOutput(marker("C"))
        submitted.expectOutput(prompt, effects: [boundary("A")])
    }

    @Test
    func alternatePageIgnoresPromptsEvenAtTheBottom() throws {
        var child = try terminal(8, 1, history: 1, showing: "\u{1b}[?1049h")
        #expect(child.alternate)
        child.expectOutput(marker("A") + "X" + marker("A") + marker("A"))
        child.expectOutput("\u{1b}[6n", effects: [.reply("\u{1b}[1;2R")])
        #expect(child.historyCount == 0)
    }

    @Test(arguments: [1...2, 2...3])
    func partialScrollRegionsDoNotAdvanceThePromptRow(region: ClosedRange<Int>) throws {
        var child = try terminal(8, 3, history: 1)
        let bottom = region.upperBound
        let margins = "\u{1b}[\(region.lowerBound);\(bottom)r"
        child.expectOutput(margins + "\u{1b}[\(bottom);1H")
        child.expectOutput(marker("A"), effects: [boundary("A")])
        child.expectOutput("X" + marker("A"))
        #expect(child.viewport()[bottom - 2][0].text == "X")
        #expect(child.historyCount == 0)
        child.expectOutput("\u{1b}[6n", effects: [.reply("\u{1b}[\(bottom);1R")])
    }

    @Test(arguments: [1, 4], ["L", "M"])
    func lineEditsPreservePromptsOutsideTheEditedRows(row: Int, action: String) throws {
        var child = try terminal(8, 4, history: 1)
        let place = "\u{1b}[\(row);1H"
        child.expectOutput(place + marker("A") + "$", effects: [boundary("A")])
        child.expectOutput("\u{1b}[1;3r\u{1b}[2;1H\u{1b}[\(action)")
        child.expectOutput(place + marker("A"))
    }

    @Test
    func promptScrollKeepsTheSavedViewportUntilItsOldestRowIsEvicted() throws {
        var parent = try terminal(8, 2, history: 2, showing: "A\r\nB\r\nC")
        parent.scroll(by: 1)
        let saved = parent.viewport()
        #expect(saved.map { $0[0].text } == ["A", "B"])
        var branch = parent
        branch.expectOutput(marker("A"), effects: [boundary("A")])
        #expect(branch.scrolledBack == 2 && branch.historyCount == 2)
        #expect(branch.viewport() == saved)
        branch.expectOutput("D" + marker("A"), effects: [boundary("A")])
        #expect(branch.scrolledBack == 2 && branch.historyCount == 2)
        #expect(branch.viewport().map { $0[0].text } == ["B", "C"])
        branch.expectOutput("\u{1b}[6n", effects: [.reply("\u{1b}[2;1R")])
        #expect(parent.viewport() == saved)
        #expect(parent.scrolledBack == 1 && parent.historyCount == 1)
        parent.expectOutput("\u{1b}[6n", effects: [.reply("\u{1b}[2;2R")])
    }
}
