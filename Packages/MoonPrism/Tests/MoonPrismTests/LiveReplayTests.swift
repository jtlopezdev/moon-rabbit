// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

struct LiveReplayTests {
    private func running() throws -> LiveSession {
        var session = LiveSession(size: try #require(LiveSize(columns: 6, rows: 2)))
        try #require(session.start() == true)
        return session
    }

    @Test
    func resizePreservesScrollbackAndModesWhileReplayKeepsBothBells() throws {
        let original = try #require(LiveSize(columns: 4, rows: 2))
        let narrow = try #require(LiveSize(columns: 3, rows: 2))
        var start = LiveSession(size: original, historyLimit: 10)
        try #require(start.start() == true)
        let output = LiveObservation.output(Array("A\r\nB\r\nC\u{1b}[?1;2004h".utf8))
        let bells = LiveObservation.output([7, 7])
        let query = LiveObservation.output(Array("\u{1b}[6n".utf8))

        let live = start.replay([output])
        expectInitialOutput(live)
        let parent = live.state.replay([.scroll(by: 1)])
        #expect(parent.effects == [[]])
        expectScrolled(parent.state, at: original)
        let resized = parent.state.replay([.resize(narrow)])
        #expect(resized.effects == [[]])
        expectScrolled(resized.state, at: narrow)
        let rang = resized.state.replay([bells])
        #expect(rang.effects == [[.bell, .bell]])
        let answer = rang.state.replay([query])
        #expect(answer.effects == [[.reply(Array("\u{1b}[2;2R".utf8))]])
        expectFinalPage(answer.state, at: narrow)
        expectScrolled(parent.state, at: original)

        let whole = start.replay([output, .scroll(by: 1), .resize(narrow), bells, query])
        let steps = live.effects + parent.effects + resized.effects + rang.effects + answer.effects
        #expect(whole.effects == steps)
        expectFinalPage(whole.state, at: narrow)
    }

    private func expectInitialOutput(_ live: LiveReplay) {
        #expect(live.effects == [[]])
        #expect(live.state.historyCount == 1)
        #expect(live.state.viewport().map { $0.map(\.text).joined() } == ["B", "C"])
        #expect(live.state.applicationCursor)
        #expect(live.state.bracketedPaste)
    }

    private func expectScrolled(_ session: LiveSession, at size: LiveSize) {
        #expect(session.size == size)
        #expect(session.scrolledBack == 1)
        #expect(session.cursor == nil)
        #expect(session.viewport().map { $0.map(\.text).joined() } == ["A", "B"])
        #expect(session.applicationCursor)
        #expect(session.bracketedPaste)
    }

    private func expectFinalPage(_ session: LiveSession, at size: LiveSize) {
        expectScrolled(session, at: size)
        #expect(session.export().utf8.elementsEqual("A\nB\nC\n".utf8))
    }

    @Test
    func resizeBeforeOrAfterTheLastByteChangesTheAnswer() throws {
        let root = try running()
        let prefix = root.replay([.output(Array("abc\u{1b}[18".utf8))])
        #expect(prefix.effects == [[]])
        let resize = LiveObservation.resize(try #require(LiveSize(columns: 4, rows: 3)))
        let finish = LiveObservation.output(Array("t\u{1b}[18t\u{7}".utf8))
        let before = LiveEffect.reply(Array("\u{1b}[8;2;6t".utf8))
        let after = LiveEffect.reply(Array("\u{1b}[8;3;4t".utf8))
        for _ in 0..<2 {
            let early = prefix.state.replay([resize, finish])
            let late = prefix.state.replay([finish, resize])
            #expect(early.effects == [[], [after, after, .bell]])
            #expect(late.effects == [[before, before, .bell], []])
            #expect(early.state.viewport() == late.state.viewport())
            #expect(early.state.textRows().map(\.text) == ["abc", "", ""])
        }
        #expect(prefix.state.columns == 6)
        #expect(root.export() == "\n\n")
    }

    @Test
    func aPendingCursorMoveUsesTheWidthAtCompletion() throws {
        let start = try running()
        let pending = start.replay([.output(Array("abcde\u{1b}[1;5".utf8))])
        let narrow = LiveObservation.resize(try #require(LiveSize(columns: 4, rows: 2)))
        let finish = LiveObservation.output(Array("HX\u{1b}[6n".utf8))
        // At four columns, column five is clamped to the last cell.
        let early = pending.state.replay([narrow, finish])
        #expect(early.state.export() == "abcXe\n")
        #expect(early.effects == [[], [.reply(Array("\u{1b}[1;4R".utf8))]])
        let late = pending.state.replay([finish, narrow])
        #expect(late.state.export() == "abcdX\n")
        #expect(late.effects == [[.reply(Array("\u{1b}[1;6R".utf8))], []])
        #expect(pending.state.export() == "abcde\n\n")
    }

    @Test
    func everySplitDeliversBothRepliesAndLaterEffectsAtTheirCompletingBytes() throws {
        let start = try running()
        let query = "\u{1b}[6n"
        let first = "a好" + query
        let bytes = Array((first + query + "\u{1b}]0;demo\u{7}\u{7}").utf8)
        let reply = LiveEffect.reply(Array("\u{1b}[1;4R".utf8))
        let expected: [LiveEffect] = [reply, reply, .title("demo"), .bell]
        let ends = [
            first.utf8.count, first.utf8.count + query.utf8.count, bytes.count - 1, bytes.count,
        ]
        for cut in 0...bytes.count {
            let complete = ends.filter { $0 <= cut }.count
            let delivery = [Array(expected.prefix(complete)), Array(expected.dropFirst(complete))]
            var direct = start
            #expect(direct.receive(bytes[..<cut]) == delivery[0], "Cut \(cut)")
            #expect(direct.receive(bytes[cut...]) == delivery[1], "Cut \(cut)")
            let run = start.replay([.output(Array(bytes[..<cut])), .output(Array(bytes[cut...]))])
            #expect(run.effects == delivery, "Cut \(cut)")
            for state in [direct, run.state] {
                #expect(state.export() == "a好\n\n")
                #expect(state.cursor?.column == 3)
            }
        }
    }

    @Test
    func admissionBelongsToTheHostAndEchoIsAnIndependentObservation() throws {
        let start = try running()
        let old = start.replay([.output(Array("one\r\ntwo\r\nthree".utf8)), .scroll(by: 1)])
        let key = LiveObservation.input([120], admitted: true)
        let refused = old.state.replay([.input([120], admitted: false)])
        let accepted = old.state.replay([key, key])
        #expect(refused.effects == [[.input([120])]])
        #expect(accepted.effects == [[.input([120])], [.input([120])]])
        #expect(refused.state.scrolledBack == 1)
        #expect(accepted.state.scrolledBack == 0)
        #expect(accepted.state.export() == "one\ntwo\nthree\n")
        let echoed = accepted.state.replay([.output([120]), .clearHistory])
        #expect(echoed.effects == [[], []])
        #expect(echoed.state.export() == "two\nthreex\n")
        #expect(old.state.historyCount == 1)
        #expect(old.state.scrolledBack == 1)
    }

    @Test
    func exitRejectsLateIOButOnlyClosingRetiresTheReading() throws {
        let initial = try running()
        var ended = initial.replay([
            .output(Array("old\r\nmid\r\nnew".utf8)), .scroll(by: 1),
        ]).state
        try #require(ended.end(.exited(0)) == true)
        let run = ended.replay([
            .output([7]), .input([13], admitted: true), .input([], admitted: false),
        ])
        #expect(run.effects == [[], [], []])
        #expect(run.state.phase == .ended(.exited(0)))
        #expect(run.state.export() == "old\nmid\nnew\n" && run.state.scrolledBack == 1)
        var closed = ended
        try #require(closed.close() == true)
        let follow = LiveObservation.scroll(by: .min)
        #expect(ended.replay([follow]).state.scrolledBack == 0)
        #expect(closed.replay([follow]).state.scrolledBack == 1)
        #expect(ended.replay([.clearHistory]).state.export() == "mid\nnew\n")
        #expect(closed.replay([.clearHistory]).state.export() == "old\nmid\nnew\n")
    }
}
