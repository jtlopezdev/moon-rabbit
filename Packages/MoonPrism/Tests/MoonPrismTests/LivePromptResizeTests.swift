// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LivePromptResizeTests {
    private let prompt = "\u{1b}]133;A\u{7}"
    private let report = LiveEffect.report(code: 133, text: "A")

    private func start(_ size: LiveSize, _ text: String, limit: Int = 1) throws -> LiveSession {
        var session = try terminal(size, history: limit)
        try #require(session.read(text).isEmpty)
        return session
    }

    @Test(arguments: [0, 1, 20_000])
    func openingBeforeOrAfterResizeGivesTheSameNextReport(limit: Int) throws {
        let cases = try [
            (liveSize(80, 24), liveSize(80, 23), String(repeating: "a\r\n", count: 23), 23),
            (liveSize(8, 2), liveSize(8, 1), "a\r\n", 1),
            (liveSize(8, 1), liveSize(8, 2), "a\r\n", limit == 0 ? 1 : 2),
            (liveSize(4, 3), liveSize(2, 3), "abc\r\n", 3),
            (liveSize(2, 3), liveSize(4, 3), "abc\r\n", 2),
        ]
        for (original, target, text, row) in cases {
            let parent = try start(original, text, limit: limit)
            let open = LiveObservation.output(prompt)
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
            let reply = LiveEffect.reply("\u{1b}[\(row);1R")
            let reports = prefix.isEmpty ? [] : [report]
            for end in ["\u{7}", "\u{1b}\\"] {
                let bytes = Array((prefix + "\u{1b}]133;A" + end).utf8)
                for cut in 0...bytes.count {
                    let actions: [LiveObservation] = [
                        .output(Array(bytes[..<cut])), .output(Array(bytes[cut...])),
                        .output("\u{1b}[6n"),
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
        let original = try liveSize(80, 24)
        let target = try liveSize(80, 23)
        let parent = try start(original, String(repeating: "a\r\n", count: 23))
        let erase = "\r\u{1b}[2K"
        let visible = prompt + "$ \u{1b}]133;B\u{7}"
        let opened = parent.replay([.output(visible)])
        #expect(opened.effects == [[report]])
        let shell = "\u{1b}]133;C;aid=7\u{7}\u{1b}]133;D;1;aid=7\u{7}\u{1b}]133;P;k=i;aid=7\u{7}$ "
        for geometry in [original, target] {
            var branch = opened.state.replay([.resize(geometry)]).state
            branch.expectOutput(erase + visible)
            branch.expectOutput(erase + "\u{1b}]133;A;k=s\u{7}")
            let zsh = parent.replay([
                .output(shell), .resize(geometry), .output(erase + shell),
            ])
            #expect(zsh.effects == [[], [], []])
        }
    }

    @Test(arguments: ["C", "D;0"])
    func aSubmittedPromptCannotBeRevivedByLaterMarkers(action: String) throws {
        var submitted = try start(liveSize(4, 3), "abc\r\n")
        submitted.expectOutput(prompt + "$ \u{1b}]133;B\u{7}", effects: [report])
        submitted.expectOutput("\u{1b}]133;\(action)\u{7}")
        for geometry in [submitted.size, try liveSize(2, 3)] {
            for intervening in ["", "B", "I", "A;k=s", "A;k=c"] {
                var child = submitted.replay([.resize(geometry)]).state
                child.expectOutput("\r\u{1b}[2K")
                if !intervening.isEmpty {
                    child.expectOutput("\u{1b}]133;\(intervening)\u{7}")
                }
                child.expectOutput(prompt, effects: [report])
                child.expectOutput(prompt)
            }
        }
    }

    @Test
    func resizingTracksThePromptIndependentlyOfTheCursorAndReader() throws {
        var child = try start(liveSize(4, 3), "one\r\nabc\r\n")
        child.expectOutput(prompt + "$ \r\nz", effects: [report])
        child.scroll(by: 1)
        try #require(child.resize(try liveSize(2, 3)) == true)
        #expect(child.scrolledBack > 0)
        child.expectOutput("\u{1b}[2;1H" + prompt)
        child.expectOutput("\u{1b}[3;1H" + prompt, effects: [report])
    }

    @Test(arguments: [0, 1])
    func onlyRetainedRowsCanBringAPromptBackFromHistory(limit: Int) throws {
        let original = try liveSize(4, 2)
        var child = try start(original, "", limit: limit)
        child.expectOutput(prompt + "$\r\nz", effects: [report])
        try #require(child.resize(try liveSize(4, 1)) == true)
        #expect(child.historyCount == limit)
        var replacement = child
        replacement.expectOutput("\r" + prompt, effects: [report])
        try #require(child.resize(original) == true)
        child.expectOutput("\u{1b}[H" + prompt, effects: (limit == 1 ? [] : [report]))
    }

    @Test
    func trimmedBlankRowDoesNotBecomeARepaintTargetWhenThePageGrows() throws {
        let original = try liveSize(4, 3)
        var child = try start(original, "\u{1b}[3;1H")
        child.expectOutput(prompt, effects: [report])
        try #require(child.resize(try liveSize(4, 2)) == true)
        try #require(child.resize(original) == true)
        child.expectOutput("\u{1b}[3;1H" + prompt, effects: [report])
    }
}

extension LivePromptResizeTests {
    @Test
    func reflowReusesAWrappedRowOnlyWhenItsStartStillAligns() throws {
        var parent = try start(liveSize(4, 3), "abcde\r")
        parent.expectOutput(prompt, effects: [report])
        var aligned = parent
        try #require(aligned.resize(try liveSize(2, 3)) == true)
        aligned.expectOutput("\u{1b}[6n" + prompt, effects: [.reply("\u{1b}[3;1R")])
        try #require(parent.resize(try liveSize(5, 3)) == true)
        parent.expectOutput("\r" + prompt, effects: [report])
    }

    @Test
    func reflowFollowsThePromptIntoAndOutOfHistoryUntilCleared() throws {
        var child = try start(liveSize(4, 2), "abcd\r\n", limit: 3)
        child.expectOutput(prompt + "abcz\r\nx", effects: [report])
        try #require(child.resize(try liveSize(2, 2)) == true)
        #expect(child.historyCount == 3)
        var cleared = child
        cleared.clearHistory()
        try #require(cleared.resize(try liveSize(4, 3)) == true)
        cleared.expectOutput("\u{1b}[H" + prompt, effects: [report])
        try #require(child.resize(try liveSize(4, 3)) == true)
        #expect(child.historyCount == 0)
        child.expectOutput("\u{1b}[2;1H" + prompt)
    }

    @Test
    func losingTheRowDoesNotTurnASecondaryPromptIntoAPrimaryOne() throws {
        var child = try start(liveSize(4, 2), "", limit: 0)
        child.expectOutput(prompt + "$\r\nz", effects: [report])
        try #require(child.resize(try liveSize(4, 1)) == true)
        child.expectOutput("\r\u{1b}]133;A;k=s\u{7}")
        child.expectOutput(prompt, effects: [report])
    }

    @Test
    func resizingAnInactivePageCannotUndoSubmission() throws {
        var child = try start(liveSize(4, 3), "abc\r\n")
        child.expectOutput(prompt + "\u{1b}[?1049h", effects: [report])
        try #require(child.resize(try liveSize(2, 3)) == true)
        child.expectOutput(prompt + "\u{1b}[?1049l")
        child.expectOutput("\u{1b}]133;B\u{7}")
        child.expectOutput(prompt, effects: [report])
        child.expectOutput(prompt)
    }

    @Test
    func aMarginResetAndTrimKeepTheSurvivingRow() throws {
        var child = try start(liveSize(4, 4), "\u{1b}[1;2r\u{1b}[2;1H")
        child.expectOutput(prompt + "$\r", effects: [report])
        try #require(child.resize(try liveSize(4, 2)) == true)
        #expect(child.historyCount == 0)
        child.expectOutput(prompt)
        child.expectOutput("X" + prompt, effects: [report])
    }

    @Test
    func anUnusedPromptRowMovesWithTheTextAboveItButNeverClamps() throws {
        var parent = try start(liveSize(4, 4), "abc\u{1b}[3;1H")
        parent.expectOutput(prompt, effects: [report])
        for height in [3, 4] {
            var child = parent
            try #require(child.resize(try liveSize(2, height)) == true)
            #expect(child.cursor?.row == height - 1)
            child.expectOutput(prompt, effects: (height == 4 ? [] : [report]))
        }
    }

    @Test
    func clearingHistoryPreservesOnlyTheLivePrompt() throws {
        var parent = try start(liveSize(4, 1), "x\r\n")
        parent.expectOutput(prompt, effects: [report])
        var live = parent
        live.clearHistory()
        live.expectOutput(prompt)
        parent.expectOutput("\r\n")
        parent.clearHistory()
        parent.expectOutput(prompt, effects: [report])
    }

    @Test(arguments: ["\u{1b}[T", "\u{1b}M", "\u{1b}[L"])
    func shiftedPromptFollowsItsRowThroughReflow(move: String) throws {
        var child = try start(liveSize(4, 3), "old\r\n")
        child.expectOutput(prompt + "$\r\nz\r\nq\u{1b}[H" + move, effects: [report])
        try #require(child.resize(try liveSize(2, 3)) == true)
        #expect(child.historyCount == 1)
        #expect(child.textRows().suffix(3).map(\.text) == ["", "$", "z"])
        var repaint = child
        repaint.expectOutput("\u{1b}[2;1H" + prompt)
        var inserted = child
        inserted.expectOutput(prompt, effects: [report])
        child.expectOutput("\u{1b}[M" + prompt)
        child.expectOutput("\u{1b}[M" + prompt, effects: [report])
    }

    @Test(arguments: ["\u{1b}[2T", "\u{1b}[2L", "\u{1b}[2M"])
    func discardedPromptCannotAttachToReplacementText(move: String) throws {
        var child = try start(liveSize(4, 2), "abc\r\n")
        child.expectOutput(prompt + "$\u{1b}[H" + move, effects: [report])
        try #require(child.resize(try liveSize(2, 2)) == true)
        child.expectOutput("\u{1b}[2;1H" + prompt, effects: [report])
    }
}
