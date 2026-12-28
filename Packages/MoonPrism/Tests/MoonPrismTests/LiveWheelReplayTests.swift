// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

struct LiveWheelReplayTests {
    private func running() throws -> LiveSession {
        var session = LiveSession(size: try #require(LiveSize(columns: 6, rows: 2)))
        try #require(session.start() == true)
        _ = session.read("A\r\nB\r\nC\r\nD")
        return session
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
            #expect(early.effects == [cut == enable.count ? [press] : [], []])
            #expect(early.state.scrolledBack == (cut == enable.count ? 0 : 1))
            let resumed = early.state.replay([.scroll(by: -1), up])
            #expect(resumed.effects == [[], [press]])
            #expect(resumed.state.viewport() == start.viewport())
            #expect(late.effects == [[], [press], [press]])
            #expect(late.state.scrolledBack == 0)
            #expect(late.state.viewport() == start.viewport())
            #expect(late.state.export() == start.export())
            #expect(prefix.state.scrolledBack == 0)
        }
    }

    @Test(arguments: [true, false])
    func admissionDoesNotChangeTheRouteOrLoseAPendingDisable(_ admitted: Bool) throws {
        var session = try running()
        _ = session.read("\u{1b}[?1000;1006h\u{1b}[?1006")
        let disable = LiveObservation.output([108])
        let gesture = LiveObservation.wheel(lines: 1, column: 2, row: 1, admitted: admitted)
        let reported = session.replay([gesture, disable])
        let local = session.replay([disable, gesture])
        #expect(reported.effects == [[press], []])
        #expect(reported.state.scrolledBack == 0)
        #expect(reported.state.export() == session.export())
        let next = reported.state.replay([gesture])
        #expect(next.effects == [[]])
        #expect(next.state.scrolledBack == 1)
        #expect(local.effects == [[], []])
        #expect(local.state.scrolledBack == 1)
        #expect(local.state.viewport().map { $0.map(\.text).joined() } == ["B", "C"])
        #expect(local.state.export() == session.export())
    }

    @Test
    func reachingLiveOutputDoesNotSplitAGesture() throws {
        var session = try running()
        _ = session.read("\u{1b}[?1000;1006h")
        let reader = session.replay([.scroll(by: 1), up])
        #expect(reader.effects == [[], []])
        #expect(reader.state.scrolledBack == 2)
        let down = LiveObservation.wheel(lines: -3, column: 0, row: 1, admitted: true)
        let live = reader.state.replay([down])
        #expect(live.effects == [[]])
        #expect(live.state.scrolledBack == 0)
        let next = live.state.replay([down, up])
        let presses = Array("\u{1b}[<65;1;2M\u{1b}[<65;1;2M\u{1b}[<65;1;2M".utf8)
        #expect(next.effects == [[.input(presses)], [press]])
        #expect(reader.state.scrolledBack == 2)
    }

    @Test
    func onlyTheGestureChangesRouteWhenSwitchingPages() throws {
        var session = try running()
        _ = session.read("\u{1b}[?1000;1006h")
        session.scroll(by: 1)
        let raw = LiveObservation.input(Array("\u{1b}[<64;3;2M".utf8), admitted: true)
        let local = session.replay([up])
        let bytes = session.replay([raw])
        #expect(local.effects == [[]])
        #expect(local.state.scrolledBack == 2)
        #expect(bytes.effects == [[press]])
        #expect(bytes.state.scrolledBack == 0)
        let alternate = session.replay([.output(Array("\u{1b}[?1049h".utf8)), up, raw])
        #expect(alternate.state.alternate)
        #expect(alternate.effects == [[], [press], [press]])
        let reset = alternate.state.replay([.output([27, 99]), up, raw])
        #expect(reset.effects == [[.reset], [], [press]])
        #expect(session.scrolledBack == 1)
    }

    @Test
    func reportsUseTheRectangleAtTheGesture() throws {
        var session = try running()
        _ = session.read("\u{1b}[?1000;1006h")
        let shrink = LiveObservation.resize(try #require(LiveSize(columns: 4, rows: 3)))
        let grow = LiveObservation.resize(try #require(LiveSize(columns: 12, rows: 2)))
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
        _ = session.read(String(repeating: "\r\n", count: 500))
        let large = LiveObservation.wheel(lines: .max, column: .min, row: .min, admitted: true)
        let local = session.replay([.wheel(lines: 2, column: 1, row: 0, admitted: false)])
        #expect(local.effects == [[]])
        #expect(local.state.scrolledBack == 2)
        let oldest = session.replay([large])
        #expect(oldest.effects == [[]])
        #expect(oldest.state.scrolledBack == 502)
        _ = session.read("\u{1b}[?1000;1006h")
        let down = LiveObservation.wheel(lines: .min, column: .min, row: .min, admitted: true)
        let wire = session.replay([large, down])
        let ups = String(repeating: "\u{1b}[<64;1;1M", count: 500)
        let downs = String(repeating: "\u{1b}[<65;1;1M", count: 500)
        #expect(wire.effects == [[.input(Array(ups.utf8))], [.input(Array(downs.utf8))]])
    }

    @Test
    func exitLeavesHistoryReadableAndCloseFreezesIt() throws {
        var session = try running()
        _ = session.read("\u{1b}[?1000;1006h")
        try #require(session.end(.exited(0)) == true)
        let ended = session.replay([up])
        #expect(ended.effects == [[]])
        #expect(ended.state.scrolledBack == 1)
        try #require(session.close() == true)
        let closed = session.replay([up])
        #expect(closed.effects == [[]])
        #expect(closed.state.scrolledBack == 0)
    }
}
