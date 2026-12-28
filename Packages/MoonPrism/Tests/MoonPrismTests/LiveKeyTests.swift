// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

struct LiveKeyTests {
    @Test
    func rawObservationStillExposesItsExactBytes() {
        let raw = LiveObservation.input([27, 91, 65], admitted: true)
        guard case .input(let bytes, admitted: true) = raw else {
            Issue.record("Expected the original byte observation")
            return
        }
        #expect(bytes.first == 27 && bytes == [27, 91, 65])
        #expect(raw != .key(.up, admitted: true))
        #expect(raw == .input(.bytes([27, 91, 65]), admitted: true))
    }

    @Test
    func anArrowUsesTheLastCompleteModeAtItsOwnStep() throws {
        var session = LiveSession(size: try #require(LiveSize(columns: 6, rows: 2)))
        try #require(session.start() == true)
        let sequence = Array("\u{1b}[?1h".utf8)
        let up = LiveObservation.input(.key(.up), admitted: true)
        let normal = LiveEffect.input([27, 91, 65])
        let application = LiveEffect.input([27, 79, 65])
        for cut in 0...sequence.count {
            let before = session.replay([.output(Array(sequence.prefix(cut)))])
            let rest = LiveObservation.output(Array(sequence.dropFirst(cut)))
            let early = before.state.replay([up, rest, up, up])
            let late = before.state.replay([rest, up, up, up])
            let first = cut == sequence.count ? application : normal
            #expect(early.effects == [[first], [], [application], [application]])
            #expect(late.effects == [[], [application], [application], [application]])
            #expect(early.state.export() == "\n\n")
            #expect(early.state.viewport() == late.state.viewport())
        }
        #expect(!session.applicationCursor)
    }
}

extension LiveKeyTests {
    @Test
    func modifiedAndFunctionKeysIgnoreCursorMode() throws {
        var session = LiveSession(size: try #require(LiveSize(columns: 4, rows: 1)))
        try #require(session.start() == true)
        let keys: [(LiveKey, String, String)] = [
            (.up, "[A", "[1;6A"), (.down, "[B", "[1;6B"), (.left, "[D", "[1;6D"),
            (.right, "[C", "[1;6C"), (.home, "[H", "[1;6H"), (.end, "[F", "[1;6F"),
            (.f1, "OP", "[1;6P"), (.f2, "OQ", "[1;6Q"), (.f3, "OR", "[1;6R"),
            (.f4, "OS", "[1;6S"), (.f5, "[15~", "[15;6~"), (.f6, "[17~", "[17;6~"),
            (.f7, "[18~", "[18;6~"), (.f8, "[19~", "[19;6~"), (.f9, "[20~", "[20;6~"),
            (.f10, "[21~", "[21;6~"), (.f11, "[23~", "[23;6~"), (.f12, "[24~", "[24;6~"),
            (.insert, "[2~", "[2;6~"), (.delete, "[3~", "[3;6~"),
            (.pageUp, "[5~", "[5;6~"), (.pageDown, "[6~", "[6;6~"),
        ]
        let app = session.replay([.output(Array("\u{1b}[?1h".utf8))]).state
        for (key, normal, modified) in keys {
            let chord = LiveInput.key(key, modifiers: [.control, .shift])
            #expect(session.encode(.key(key)) == [27] + normal.utf8)
            #expect(session.encode(chord) == [27] + modified.utf8)
            #expect(app.encode(chord) == [27] + modified.utf8)
        }
        #expect(app.encode(.key(.f1)) == [27, 79, 80])
        #expect(app.encode(.key(.end)) == [27, 79, 70])
        #expect(app.encode(.key(.pageUp)) == [27, 91, 53, 126])
    }

    @Test
    func refusedKeysKeepHistoryAndQueriesStayOrderedWithoutEcho() throws {
        var session = LiveSession(size: try #require(LiveSize(columns: 6, rows: 1)))
        try #require(session.start() == true)
        let old = session.replay([.output(Array("old\r\nnew\u{1b}[?1h".utf8)), .scroll(by: 1)])
        let refused = old.state.replay([.input(.key(.home), admitted: false)])
        #expect(refused.effects == [[.input([27, 79, 72])]])
        #expect(refused.state.scrolledBack == 1)
        let input = LiveObservation.input(.key(.home), admitted: true)
        let run = refused.state.replay([
            input, .output(Array("\u{1b}[6n\u{1b}[?1l".utf8)), input,
            .input(.key(.f5, modifiers: [.alt]), admitted: true),
            .input(.key(.left, modifiers: [.shift, .alt, .control]), admitted: true),
        ])
        #expect(
            run.effects == [
                [.input([27, 79, 72])], [.reply(Array("\u{1b}[1;4R".utf8))],
                [.input([27, 91, 72])],
                [.input(Array("\u{1b}[15;3~".utf8))], [.input(Array("\u{1b}[1;8D".utf8))],
            ])
        #expect(run.state.scrolledBack == 0)
        #expect(run.state.export() == "old\nnew\n")
        #expect(old.state.scrolledBack == 1)
    }

    @Test
    func resetRestoresNormalKeysAndOnlyRunningSessionsProposeThem() throws {
        var session = LiveSession(size: try #require(LiveSize(columns: 6, rows: 2)))
        let key = LiveObservation.input(.key(.down), admitted: true)
        #expect(session.replay([key]).effects == [[]])
        try #require(session.start() == true)
        let run = session.replay([.output(Array("\u{1b}[?1h\u{1b}c".utf8)), key])
        #expect(run.effects == [[.reset], [.input([27, 91, 66])]])
        try #require(session.end(.exited(0)) == true)
        #expect(session.replay([key]).effects == [[]])
        try #require(session.close() == true)
        #expect(session.replay([key]).effects == [[]])
    }
}
