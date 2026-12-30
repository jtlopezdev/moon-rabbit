// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

struct LivePromptResizeTests {
    private let prompt = "\u{1b}]133;A\u{7}"
    private let report = LiveEffect.report(code: 133, text: "A")

    private func size(_ columns: Int, _ rows: Int) throws -> LiveSize {
        try #require(LiveSize(columns: columns, rows: rows))
    }

    private func start(_ size: LiveSize, _ text: String, limit: Int = 1) throws -> LiveSession {
        var session = LiveSession(size: size, historyLimit: limit)
        try #require(session.start() == true)
        try #require(session.read(text).isEmpty)
        return session
    }

    @Test(arguments: [0, 1, 20_000])
    func openingBeforeOrAfterResizeGivesTheSameNextReport(limit: Int) throws {
        let cases = try [
            (size(80, 24), size(80, 23), String(repeating: "a\r\n", count: 23), 23),
            (size(8, 2), size(8, 1), "a\r\n", 1),
            (size(8, 1), size(8, 2), "a\r\n", limit == 0 ? 1 : 2),
            (size(4, 3), size(2, 3), "abc\r\n", 3),
            (size(2, 3), size(4, 3), "abc\r\n", 2),
        ]
        for (original, target, text, row) in cases {
            let parent = try start(original, text, limit: limit)
            let open = LiveObservation.output(Array(prompt.utf8))
            let early = parent.replay([open, .resize(target)])
            let late = parent.replay([.resize(target), open])
            #expect(early.effects == [[report], []])
            #expect(late.effects == [[], [report]])
            #expect(early.state.viewport() == late.state.viewport())
            checkNextMarker(early.state, control: late.state, promptRow: row)
            #expect(parent.size == original)
            #expect(parent.replay([open]).effects == [[report]])
        }
    }

    private func checkNextMarker(_ resized: LiveSession, control: LiveSession, promptRow: Int) {
        for prefix in ["", "X"] {
            let row = min(control.rows, promptRow + prefix.count)
            let reply = LiveEffect.reply(Array("\u{1b}[\(row);1R".utf8))
            let reports = prefix.isEmpty ? [] : [report]
            for end in ["\u{7}", "\u{1b}\\"] {
                let bytes = Array((prefix + "\u{1b}]133;A" + end).utf8)
                for cut in 0...bytes.count {
                    let actions: [LiveObservation] = [
                        .output(Array(bytes[..<cut])), .output(Array(bytes[cut...])),
                        .output(Array("\u{1b}[6n".utf8)),
                    ]
                    let early = resized.replay(actions)
                    let late = control.replay(actions)
                    let expected =
                        cut == bytes.count ? [reports, [], [reply]] : [[], reports, [reply]]
                    #expect(late.effects == expected)
                    #expect(early.effects == expected)
                    #expect(early.state.viewport() == late.state.viewport())
                    #expect(early.state.export() == late.state.export())
                }
            }
        }
    }

    @Test
    func visiblePromptKeepsMarkerSemanticsAcrossResize() throws {
        let original = try size(80, 24)
        let target = try size(80, 23)
        let parent = try start(original, String(repeating: "a\r\n", count: 23))
        let erase = "\r\u{1b}[2K"
        let visible = prompt + "$ \u{1b}]133;B\u{7}"
        let opened = parent.replay([.output(Array(visible.utf8))])
        #expect(opened.effects == [[report]])
        let shell = "\u{1b}]133;C;aid=7\u{7}\u{1b}]133;D;1;aid=7\u{7}\u{1b}]133;P;k=i;aid=7\u{7}$ "
        for geometry in [original, target] {
            var branch = opened.state.replay([.resize(geometry)]).state
            #expect(branch.read(erase + visible).isEmpty)
            #expect(branch.read(erase + "\u{1b}]133;A;k=s\u{7}").isEmpty)
            let zsh = parent.replay([
                .output(Array(shell.utf8)), .resize(geometry), .output(Array((erase + shell).utf8)),
            ])
            #expect(zsh.effects == [[], [], []])
        }
    }

    @Test(arguments: ["C", "D;0"])
    func aSubmittedPromptCannotBeRevivedByLaterMarkers(action: String) throws {
        var submitted = try start(size(4, 3), "abc\r\n")
        #expect(submitted.read(prompt + "$ \u{1b}]133;B\u{7}") == [report])
        #expect(submitted.read("\u{1b}]133;\(action)\u{7}").isEmpty)
        for geometry in [submitted.size, try size(2, 3)] {
            for intervening in ["", "B", "I", "A;k=s", "A;k=c"] {
                var child = submitted.replay([.resize(geometry)]).state
                #expect(child.read("\r\u{1b}[2K").isEmpty)
                if !intervening.isEmpty {
                    #expect(child.read("\u{1b}]133;\(intervening)\u{7}").isEmpty)
                }
                #expect(child.read(prompt) == [report])
                #expect(child.read(prompt).isEmpty)
            }
        }
    }

    @Test
    func resizingTracksThePromptIndependentlyOfTheCursorAndReader() throws {
        var child = try start(size(4, 3), "one\r\nabc\r\n")
        #expect(child.read(prompt + "$ \r\nz") == [report])
        child.scroll(by: 1)
        let narrow = try size(2, 3)
        try #require(child.resize(narrow) == true)
        #expect(child.scrolledBack > 0)
        #expect(child.read("\u{1b}[2;1H" + prompt).isEmpty)
        #expect(child.read("\u{1b}[3;1H" + prompt) == [report])
    }

    @Test(arguments: [0, 1])
    func onlyRetainedRowsCanBringAPromptBackFromHistory(limit: Int) throws {
        let original = try size(4, 2)
        var child = try start(original, "", limit: limit)
        #expect(child.read(prompt + "$\r\nz") == [report])
        let short = try size(4, 1)
        try #require(child.resize(short) == true)
        #expect(child.historyCount == limit)
        var replacement = child
        #expect(replacement.read("\r" + prompt) == [report])
        try #require(child.resize(original) == true)
        #expect(child.read("\u{1b}[H" + prompt) == (limit == 1 ? [] : [report]))
    }

    @Test
    func trimmedBlankRowDoesNotBecomeARepaintTargetWhenThePageGrows() throws {
        let original = try size(4, 3)
        var child = try start(original, "\u{1b}[3;1H")
        #expect(child.read(prompt) == [report])
        let shorter = try size(4, 2)
        try #require(child.resize(shorter) == true)
        try #require(child.resize(original) == true)
        #expect(child.read("\u{1b}[3;1H" + prompt) == [report])
    }
}

extension LivePromptResizeTests {
    @Test
    func reflowReusesAWrappedRowOnlyWhenItsStartStillAligns() throws {
        var parent = try start(size(4, 3), "abcde\r")
        #expect(parent.read(prompt) == [report])
        var aligned = parent
        try #require(aligned.resize(try size(2, 3)) == true)
        #expect(aligned.read("\u{1b}[6n" + prompt) == [.reply(Array("\u{1b}[3;1R".utf8))])
        try #require(parent.resize(try size(5, 3)) == true)
        #expect(parent.read("\r" + prompt) == [report])
    }

    @Test
    func reflowFollowsThePromptIntoAndOutOfHistoryUntilCleared() throws {
        var child = try start(size(4, 2), "abcd\r\n", limit: 3)
        #expect(child.read(prompt + "abcz\r\nx") == [report])
        try #require(child.resize(try size(2, 2)) == true)
        #expect(child.historyCount == 3)
        var cleared = child
        cleared.clearHistory()
        try #require(cleared.resize(try size(4, 3)) == true)
        #expect(cleared.read("\u{1b}[H" + prompt) == [report])
        try #require(child.resize(try size(4, 3)) == true)
        #expect(child.historyCount == 0)
        #expect(child.read("\u{1b}[2;1H" + prompt).isEmpty)
    }

    @Test
    func losingTheRowDoesNotTurnASecondaryPromptIntoAPrimaryOne() throws {
        var child = try start(size(4, 2), "", limit: 0)
        #expect(child.read(prompt + "$\r\nz") == [report])
        try #require(child.resize(try size(4, 1)) == true)
        #expect(child.read("\r\u{1b}]133;A;k=s\u{7}").isEmpty)
        #expect(child.read(prompt) == [report])
    }

    @Test
    func resizingAnInactivePageCannotUndoSubmission() throws {
        var child = try start(size(4, 3), "abc\r\n")
        #expect(child.read(prompt + "\u{1b}[?1049h") == [report])
        try #require(child.resize(try size(2, 3)) == true)
        #expect(child.read(prompt + "\u{1b}[?1049l").isEmpty)
        #expect(child.read("\u{1b}]133;B\u{7}").isEmpty)
        #expect(child.read(prompt) == [report])
        #expect(child.read(prompt).isEmpty)
    }

    @Test
    func aMarginResetAndTrimKeepTheSurvivingRow() throws {
        var child = try start(size(4, 4), "\u{1b}[1;2r\u{1b}[2;1H")
        #expect(child.read(prompt + "$\r") == [report])
        try #require(child.resize(try size(4, 2)) == true)
        #expect(child.historyCount == 0)
        #expect(child.read(prompt).isEmpty)
        #expect(child.read("X" + prompt) == [report])
    }

    @Test
    func anUnusedPromptRowMovesWithTheTextAboveItButNeverClamps() throws {
        var parent = try start(size(4, 4), "abc\u{1b}[3;1H")
        #expect(parent.read(prompt) == [report])
        for height in [3, 4] {
            var child = parent
            try #require(child.resize(try size(2, height)) == true)
            #expect(child.cursor?.row == height - 1)
            #expect(child.read(prompt) == (height == 4 ? [] : [report]))
        }
    }

    @Test
    func clearingHistoryPreservesOnlyTheLivePrompt() throws {
        var parent = try start(size(4, 1), "x\r\n")
        #expect(parent.read(prompt) == [report])
        var live = parent
        live.clearHistory()
        #expect(live.read(prompt).isEmpty)
        #expect(parent.read("\r\n").isEmpty)
        parent.clearHistory()
        #expect(parent.read(prompt) == [report])
    }

    @Test(arguments: ["\u{1b}[T", "\u{1b}M", "\u{1b}[L"])
    func shiftedPromptFollowsItsRowThroughReflow(move: String) throws {
        var child = try start(size(4, 3), "old\r\n")
        #expect(child.read(prompt + "$\r\nz\r\nq\u{1b}[H" + move) == [report])
        try #require(child.resize(try size(2, 3)) == true)
        #expect(child.historyCount == 1)
        #expect(child.textRows().suffix(3).map(\.text) == ["", "$", "z"])
        var repaint = child
        #expect(repaint.read("\u{1b}[2;1H" + prompt).isEmpty)
        var inserted = child
        #expect(inserted.read(prompt) == [report])
        #expect(child.read("\u{1b}[M" + prompt).isEmpty)
        #expect(child.read("\u{1b}[M" + prompt) == [report])
    }

    @Test(arguments: ["\u{1b}[2T", "\u{1b}[2L", "\u{1b}[2M"])
    func discardedPromptCannotAttachToReplacementText(move: String) throws {
        var child = try start(size(4, 2), "abc\r\n")
        #expect(child.read(prompt + "$\u{1b}[H" + move) == [report])
        try #require(child.resize(try size(2, 2)) == true)
        #expect(child.read("\u{1b}[2;1H" + prompt) == [report])
    }
}
