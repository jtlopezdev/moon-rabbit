// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveWheelReplayTests {
    private func running() throws -> LiveSession {
        try terminal(6, 2, showing: "A\r\nB\r\nC\r\nD")
    }

    private let up = LiveObservation.wheel(lines: 1, column: 2, row: 1, admitted: true)
    private let press = LiveEffect.input(Array("\u{1b}[<64;3;2M".utf8))

    @Test(arguments: [1000, 1002, 1003])
    func theLastByteOfTrackingChangesTheRoute(_ tracking: Int) throws {
        let start = try running()
        let enable = Array("\u{1b}[?\(tracking);1006h".utf8)
        for cut in 0...enable.count {
            let prefix = start.replay([.output(Array(enable.prefix(cut)))])
            let rest = LiveObservation.output(Array(enable.dropFirst(cut)))
            let early = prefix.state.replay([up, rest])
            let late = prefix.state.replay([rest, up, up])
            #expect(prefix.effects == [[]])
            early.check(
                effects: [cut == enable.count ? [press] : [], []],
                scrolledBack: (cut == enable.count ? 0 : 1))
            let resumed = early.state.replay([.scroll(by: -1), up])
            #expect(resumed.effects == [[], [press]])
            #expect(resumed.state.viewport() == start.viewport())
            late.check(effects: [[], [press], [press]], scrolledBack: 0)
            #expect(late.state.viewport() == start.viewport())
            #expect(late.state.export() == start.export())
            #expect(prefix.state.scrolledBack == 0)
        }
    }

    @Test(arguments: [true, false])
    func admissionDoesNotChangeTheRouteOrLoseAPendingDisable(_ admitted: Bool) throws {
        var session = try running()
        session.read("\u{1b}[?1000;1006h\u{1b}[?1006")
        let disable = LiveObservation.output([108])
        let gesture = LiveObservation.wheel(lines: 1, column: 2, row: 1, admitted: admitted)
        let reported = session.replay([gesture, disable])
        let local = session.replay([disable, gesture])
        reported.check(effects: [[press], []], scrolledBack: 0)
        #expect(reported.state.export() == session.export())
        let next = reported.state.replay([gesture])
        next.check(effects: [[]], scrolledBack: 1)
        local.check(effects: [[], []], scrolledBack: 1)
        #expect(local.state.visible == ["B", "C"])
        #expect(local.state.export() == session.export())
    }

    @Test
    func reachingLiveOutputChangesOnlyTheNextGestureAndNeverReinterpretsRawBytes() throws {
        var session = try running()
        session.read("\u{1b}[?1000;1006h")
        let reader = session.replay([.scroll(by: 1), up])
        reader.check(effects: [[], []], scrolledBack: 2)
        let down = LiveObservation.wheel(lines: -3, column: 0, row: 1, admitted: true)
        let live = reader.state.replay([down])
        live.check(effects: [[]], scrolledBack: 0)
        let presses = Array(String(repeating: "\u{1b}[<65;1;2M", count: 3).utf8)
        #expect(live.state.replay([down, up]).effects == [[.input(presses)], [press]])
        #expect(reader.state.scrolledBack == 2)

        session.scroll(by: 1)
        let raw = LiveObservation.input(Array("\u{1b}[<64;3;2M".utf8), admitted: true)
        let bytes = session.replay([raw])
        let local = session.replay([up])
        #expect(local.effects == [[]] && local.state.scrolledBack == 2)
        bytes.check(effects: [[press]], scrolledBack: 0)
        let alternate = session.replay([.output("\u{1b}[?1049h"), up, raw])
        #expect(alternate.state.alternate)
        #expect(alternate.effects == [[], [press], [press]])
        let reset = alternate.state.replay([.output([27, 99]), up, raw])
        #expect(reset.effects == [[.reset], [], [press]])
        #expect(session.scrolledBack == 1)
    }

    @Test
    func reportsUseTheRectangleAtTheGesture() throws {
        var session = try running()
        session.read("\u{1b}[?1000;1006h")
        let shrink = LiveObservation.resize(try liveSize(4, 3))
        let grow = LiveObservation.resize(try liveSize(12, 2))
        let edge = LiveObservation.wheel(lines: 1, column: .max, row: .max, admitted: true)
        let idle = LiveObservation.wheel(lines: 0, column: 0, row: 0, admitted: true)
        let run = session.replay([edge, shrink, idle, edge, grow, edge])
        let before = LiveEffect.input(Array("\u{1b}[<64;6;2M".utf8))
        let narrow = LiveEffect.input(Array("\u{1b}[<64;4;3M".utf8))
        let wide = LiveEffect.input(Array("\u{1b}[<64;12;2M".utf8))
        #expect(run.effects == [[before], [], [], [narrow], [], [wide]])
        #expect(session.columns == 6 && session.rows == 2)
    }

    @Test
    func onlyWireReportsAreCapped() throws {
        var session = try running()
        session.read(String(repeating: "\r\n", count: 500))
        let large = LiveObservation.wheel(lines: .max, column: .min, row: .min, admitted: true)
        let local = session.replay([.wheel(lines: 2, column: 1, row: 0, admitted: false)])
        local.check(effects: [[]], scrolledBack: 2)
        let oldest = session.replay([large])
        oldest.check(effects: [[]], scrolledBack: 502)
        session.read("\u{1b}[?1000;1006h")
        let down = LiveObservation.wheel(lines: .min, column: .min, row: .min, admitted: true)
        let wire = session.replay([large, down])
        let ups = String(repeating: "\u{1b}[<64;1;1M", count: 500)
        let downs = String(repeating: "\u{1b}[<65;1;1M", count: 500)
        #expect(wire.effects == [[.input(Array(ups.utf8))], [.input(Array(downs.utf8))]])
    }

    @Test
    func exitLeavesHistoryReadableAndCloseFreezesIt() throws {
        var session = try running()
        session.read("\u{1b}[?1000;1006h")
        try #require(session.end(.exited(0)) == true)
        let ended = session.replay([up])
        ended.check(effects: [[]], scrolledBack: 1)
        try #require(session.close() == true)
        let closed = session.replay([up])
        closed.check(effects: [[]], scrolledBack: 0)
    }
}
