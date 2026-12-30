// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

import MoonPrism
import Testing

struct LiveTrackpadTests {
    private let press = LiveEffect.input(Array("\u{1b}[<64;3;2M".utf8))
    private let down = LiveEffect.input(Array("\u{1b}[<65;3;2M".utf8))

    private func running(tracking: Bool = true) throws -> LiveSession {
        var session = LiveSession(size: try #require(LiveSize(columns: 6, rows: 2)))
        try #require(session.start() == true)
        _ = session.read("A\r\nB\r\nC\r\nD")
        if tracking { _ = session.read("\u{1b}[?1000;1006h") }
        return session
    }

    private func move(
        _ units: Int, _ phase: LiveWheelSample.Phase = .changed, height: Int = 10,
        target: LiveWheelSample.Target = .cell(column: 2, row: 1), admitted: Bool = true
    ) -> LiveObservation {
        .trackpad(
            LiveWheelSample(delta: units, unitsPerLine: height, phase: phase, target: target),
            admitted: admitted)
    }

    @Test(arguments: 10...30)
    func eachPointCountsOnce(height: Int) throws {
        let steps = Array(repeating: move(1, height: height), count: height)
        let run = try running().replay(steps)
        #expect(run.effects == Array(repeating: [], count: height - 1) + [[press]])
        #expect(run.state.replay(steps).effects == run.effects)
    }

    @Test
    func aReturnToLiveCannotHideALocalScroll() throws {
        let start = try running()
        let up = move(10, .began, target: .local)
        let down = LiveObservation.wheel(lines: -1, column: 2, row: 1, admitted: false)
        let roundTrip = start.replay([up, down])
        let still = start.replay([move(0, .began), move(0, .ended)])
        #expect(roundTrip.effects == still.effects && still.effects == [[], []])
        #expect(roundTrip.state.viewport() == still.state.viewport())
        #expect(roundTrip.wheelSteps.map(\.scrolledBack) == [1, 0])
        #expect(roundTrip.wheelSteps.map(\.action) == [.scroll(by: 1), .scroll(by: -1)])
        #expect(still.wheelSteps.map(\.action) == [nil, nil])
        #expect(still.wheelSteps.map(\.sample.phase) == [.began, .ended])
        let missingUp = start.replay([down])
        #expect(missingUp.effects == [[self.down]])
        #expect(missingUp.wheelSteps.map(\.scrolledBack) == [0])
    }

    @Test
    func clampedScrollAndRefusedReportKeepTheirDistinctActions() throws {
        let start = try running()
        let local = move(50, .began, target: .local)
        let turn = move(-20, .changed, admitted: false)
        let script = [local, local, turn, .clearHistory, turn]
        let run = start.replay(script)
        let bytes = Array(String(repeating: "\u{1b}[<65;3;2M", count: 2).utf8)
        #expect(run.wheelSteps.map(\.scrolledBack) == [2, 2, 0, 0])
        #expect(
            run.wheelSteps.map(\.action) == [
                .scroll(by: 5), .scroll(by: 5), .scroll(by: -2), .report(bytes),
            ])
        #expect(run.effects == [[], [], [], [], [.input(bytes)]])
        #expect(start.replay(script).wheelSteps == run.wheelSteps)
        #expect(start.historyCount == 2 && run.state.historyCount == 0)
    }

    @Test
    func momentumCompletesTheDirectMovementOnEachBranch() throws {
        let start = try running()
        let prefix = start.replay([move(5, .began), move(2), move(1, .ended)])
        #expect(prefix.effects == [[], [], []])
        let tail = [move(1, .momentumBegan), move(1, .momentumChanged), move(14, .momentumEnded)]
        let run = prefix.state.replay(tail)
        #expect(run.effects == [[], [press], [press]])
        #expect(run.state.replay([move(6, .momentumChanged)]).effects == [[]])
        #expect(prefix.state.replay([move(2, .began)]).effects == [[]])
        #expect(prefix.state.replay([move(2, .changed)]).effects == [[]])
        #expect(prefix.state.replay([move(2, .unphased)]).effects == [[]])
        #expect(
            prefix.state.replay([move(0, .cancelled), move(2, .momentumBegan)]).effects == [[], []])
        #expect(prefix.state.replay(tail).effects == run.effects)
        #expect(start.replay(tail).effects == [[], [], [press]])
    }

    @Test
    func interruptedMomentumCanSpendOnlyItsOwnDistance() throws {
        let start = try running()
        let unphased = start.replay([move(9, .unphased)])
        let coast = start.replay([move(7, .momentumBegan), move(2, .momentumChanged)])
        #expect(unphased.effects == [[]] && coast.effects == [[], []])
        let restart = [move(1, .momentumBegan), move(9, .momentumEnded)]
        #expect(unphased.state.replay(restart).effects == [[], [press]])
        #expect(coast.state.replay(restart).effects == [[], [press]])
        #expect(coast.state.replay([move(1), move(9)]).effects == [[], [press]])
        let wheel = [move(1, .unphased), move(9, .unphased)]
        #expect(coast.state.replay(wheel).effects == [[], [press]])
        #expect(coast.state.replay([move(1, .momentumEnded)]).effects == [[press]])
    }

    @Test
    func directionReversalsCancelOnlyUnspentDistance() throws {
        let start = try running()
        let run = start.replay([move(7, .began), move(-16), move(-1), move(-14), move(13), move(1)])
        #expect(run.effects == [[], [], [down], [down], [], [press]])
        #expect(run.state.scrolledBack == 0)
        #expect(run.state.viewport() == start.viewport())
    }

    @Test
    func onlyCompatibleSamplesShareDistance() throws {
        let start = try running()
        let partial = start.replay([move(9, .began)]).state
        let discrete = LiveObservation.wheel(lines: -1, column: 2, row: 1, admitted: true)
        #expect(partial.replay([discrete, move(1)]).effects == [[down], []])
        #expect(partial.replay([move(5, height: 5)]).effects == [[press]])
        #expect(partial.replay([move(100, .cancelled), move(1)]).effects == [[], []])
        #expect(partial.replay([move(10, height: 0), move(1)]).effects == [[], []])
        #expect(partial.replay([move(10, height: -1), move(1)]).effects == [[], []])
        #expect(partial.replay([move(1, .ended), move(9)]).effects == [[press], []])
        #expect(partial.replay([move(1, .momentumBegan)]).effects == [[press]])
        let unphased = partial.replay([move(1, .unphased), move(9, .unphased), move(9, .unphased)])
        #expect(unphased.effects == [[], [press], []])
        #expect(unphased.state.replay([move(1)]).effects == [[]])
    }

    @Test
    func extremeDeltasStillLeaveTheExactRemainder() throws {
        var session = try running(tracking: false)
        func sample(_ delta: Int) -> LiveWheelSample {
            LiveWheelSample(delta: delta, unitsPerLine: .max, phase: .changed, target: .local)
        }
        #expect(session.consumeWheel(sample(2)) == nil)
        #expect(session.consumeWheel(sample(.max)) == .scroll(by: 1))
        #expect(session.consumeWheel(sample(.max - 2)) == .scroll(by: 1))
        #expect(session.consumeWheel(sample(-2)) == nil)
        #expect(session.consumeWheel(sample(.min)) == .scroll(by: -1))
        #expect(session.consumeWheel(sample(.min + 4)) == .scroll(by: -1))
    }
}

extension LiveTrackpadTests {
    @Test
    func aDeclinedReportSpendsTheCrossingOnce() throws {
        let start = try running()
        let rejected = move(24, admitted: false)
        let run = start.replay([move(3), rejected, move(2), move(1)])
        let twice = Array("\u{1b}[<64;3;2M\u{1b}[<64;3;2M".utf8)
        #expect(run.effects == [[], [.input(twice)], [], [press]])
        #expect(run.state.viewport() == start.viewport())
        #expect(run.state.scrolledBack == 0)
    }

    @Test
    func theCrossingSelectsTheCellOrLocalOverride() throws {
        let start = try running()
        let prefix = start.replay([move(9, .began, target: .cell(column: 0, row: 0))])
        let shrink = LiveObservation.resize(try #require(LiveSize(columns: 4, rows: 2)))
        let far = move(1, target: .cell(column: 5, row: 2))
        let reported = prefix.state.replay([shrink, far])
        #expect(reported.effects == [[], [.input(Array("\u{1b}[<64;4;2M".utf8))]])
        let held = prefix.state.replay([move(1, target: .local, admitted: false)])
        #expect(held.effects == [[]])
        #expect(held.state.scrolledBack == 1)
        let back = held.state.replay([move(-9, .ended), move(-2, .momentumBegan)])
        #expect(back.effects == [[], []] && back.state.scrolledBack == 0)
        #expect(back.state.replay([move(-9, .momentumEnded)]).effects == [[down]])
    }

    @Test
    func onlyTheLastModeByteCanChangeTheCrossing() throws {
        let command = Array("\u{1b}[?1000;1006h".utf8)
        let start = try running(tracking: false)
        let finish = move(1, .momentumChanged)
        for cut in 0...command.count {
            let prefix = start.replay([
                move(7, .began), .output(Array(command.prefix(cut))),
                move(0, .ended), move(2, .momentumBegan),
            ])
            let suffix = LiveObservation.output(Array(command.dropFirst(cut)))
            let early = prefix.state.replay([finish, suffix])
            let late = prefix.state.replay([suffix, finish])
            #expect(prefix.effects == [[], [], [], []])
            #expect(early.effects == [cut == command.count ? [press] : [], []])
            #expect(early.state.scrolledBack == (cut == command.count ? 0 : 1))
            #expect(late.effects == [[], [press]])
            #expect(late.state.scrolledBack == 0)
            #expect(early.state.replay([.scroll(by: -1), move(10)]).effects == [[], [press]])
        }
    }

    @Test
    func fractionsRespectTheSessionLifetime() throws {
        var session = LiveSession(size: try #require(LiveSize(columns: 6, rows: 2)))
        session = session.replay([move(9, .began)]).state
        try #require(session.start() == true)
        _ = session.read("A\r\nB\r\nC\u{1b}[?1000;1006h")
        let first = session.replay([move(1)])
        #expect(first.effects == [[]])
        session = first.state
        #expect(session.replay([move(8)]).effects == [[]])
        try #require(session.end(.exited(0)) == true)
        let ended = session.replay([move(9)])
        #expect(ended.effects == [[]] && ended.state.scrolledBack == 1)
        try #require(session.close() == true)
        let closed = session.replay([move(9)])
        #expect(closed.effects == [[]] && closed.state.scrolledBack == 0)
    }
}
