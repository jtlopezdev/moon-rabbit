// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveMouseReplayTests {
    private let enable = "\u{1b}[?1003;1006h"
    private let down = LiveMouseSample(.press(.left), column: 0, row: 0)
    private let drag = LiveMouseSample(.drag(.left), column: 5, row: 1)
    private let up = LiveMouseSample(.release(.left), column: 5, row: 1)
    private let hover = LiveMouseSample(.move, column: 2, row: 1)

    private var gestures: [LiveObservation] {
        [.mouse(down, admitted: true), .mouse(drag, admitted: true), .mouse(up, admitted: true)]
    }

    private let press = Array("\u{1b}[<0;1;1M".utf8)
    private let step = Array("\u{1b}[<32;6;2M".utf8)
    private let release = Array("\u{1b}[<0;6;2m".utf8)

    @Test
    func x10TakesOverOnTheFinalByteAndKeepsWheelsLocal() throws {
        let session = try terminal(8, 2, showing: "a\r\nb\r\nc" + enable)
        let pending = session.replay([gestures[0], .output("\u{1b}[?9")])
        #expect(pending.state.mouseAction(up) == .report(release))
        let switchMode = LiveObservation.output("h\u{1b}[?9$p\u{1b}[?1003$p")
        let rejected = LiveObservation.mouse(down, admitted: false)
        let wheel = LiveObservation.wheel(lines: 1, column: 0, row: 0, admitted: true)
        let x10 = pending.state.replay([switchMode, gestures[2], rejected] + gestures + [wheel])
        let replies = [LiveEffect.reply("\u{1b}[?9;1$y"), .reply("\u{1b}[?1003;2$y")]
        #expect(x10.effects == [replies, [], [.input(press)], [.input(press)], [], [], []])
        #expect(x10.mouseActions == [.ignored, .report(press), .report(press), .ignored, .ignored])
        #expect(x10.wheelSteps.first?.action == .scroll(by: 1))
        #expect(x10.state.scrolledBack == 1)
        let resumed = x10.state.replay([.scroll(by: -1), .output(enable), gestures[2]])
        #expect(resumed.mouseActions == [.ignored])
        #expect(resumed.state.mouseAction(hover) == .report(Array("\u{1b}[<35;3;2M".utf8)))
    }

    @Test
    func trackingBeginsOnlyWhenTheFinalByteArrives() throws {
        let session = try terminal(8, 2, showing: "one\r\ntwo")
        let bytes = Array(enable.utf8)
        let sent = [press, step, release].map { [LiveEffect.input($0)] }
        let reports = [press, step, release].map(LiveMouseAction.report)
        for cut in 0...bytes.count {
            let head = session.replay([.output(Array(bytes.prefix(cut)))])
            let tail = LiveObservation.output(Array(bytes.dropFirst(cut)))
            let early = head.state.replay(gestures + [tail])
            let late = head.state.replay([tail] + gestures)
            let complete = cut == bytes.count
            #expect(early.mouseActions == (complete ? reports : [.local, .local, .local]))
            #expect(early.effects == (complete ? sent + [[]] : [[], [], [], []]))
            #expect(late.mouseActions == reports)
            #expect(late.effects == [[]] + sent)
            #expect(early.state.export() == session.export())
            #expect(late.state.export() == session.export())
        }
    }

    @Test
    func changingEncodingWhilePressedCancelsTheGestureAtTheFinalByte() throws {
        let session = try terminal(8, 2, showing: enable)
        let pending = session.replay([gestures[0], .output("\u{1b}[?1006")])
        let finish = LiveObservation.output("l")
        let early = pending.state.replay([gestures[1], gestures[2], finish])
        let late = pending.state.replay([finish, gestures[1], gestures[2]])
        #expect(early.effects == [[.input(step)], [.input(release)], []])
        #expect(late.effects == [[], [], []])
        #expect(late.mouseActions == [.ignored, .ignored])
        #expect(late.state.mouseAction(down) == .report([27, 91, 77, 32, 33, 33]))
        #expect(pending.state.mouseAction(up) == .report(release))
    }

    @Test
    func rejectedPressAndRawBytesCannotStartADrag() throws {
        let session = try terminal(8, 2, showing: enable)
        let denied = session.replay([.mouse(down, admitted: false), gestures[1], gestures[2]])
        let raw = session.replay([.input(press, admitted: true), gestures[1], gestures[2]])
        #expect(denied.effects == [[.input(press)], [], []])
        #expect(denied.mouseActions == [.report(press), .ignored, .ignored])
        #expect(raw.effects == denied.effects)
        #expect(raw.mouseActions == [.ignored, .ignored])
        let sent = session.replay(gestures)
        #expect(sent.effects == [[.input(press)], [.input(step)], [.input(release)]])
        #expect(sent.state.replay(gestures).effects == sent.effects)
    }

    @Test
    func hoveringIsPassiveAndRequiresAdmissionToSuppressTheNextSample() throws {
        let session = try terminal(8, 2, showing: enable)
        let pass = LiveObservation.mouse(hover, admitted: true)
        let fail = LiveObservation.mouse(hover, admitted: false)
        let branch = session.replay([fail, pass, pass, .cancelMouse, pass])
        let bytes = Array("\u{1b}[<35;3;2M".utf8)
        let report = LiveMouseAction.report(bytes)
        let reply = [LiveEffect.reply(bytes)]
        #expect(branch.effects == [reply, reply, [], [], reply])
        #expect(branch.mouseActions == [report, report, .ignored, report])
        #expect(branch.state.mouseAction(hover) == .ignored)
        #expect(session.mouseAction(hover) == report)
    }

    @Test
    func aPressCannotCrossAnInterveningContextChangeEvenWhenTheFinalModesMatch() throws {
        let session = try terminal(8, 2, showing: "A\r\nB\r\nC" + enable)
        let pressed = session.replay([gestures[0]]).state
        let changes: [[LiveObservation]] = [
            [.output("\u{1b}[?1003l" + enable)], [.output("\u{1b}[?1002h" + enable)],
            [.output("\u{1b}[?1006l" + enable)], [.output("\u{1b}[?1049h\u{1b}[?1049l")],
            [.output("\u{1b}c" + enable)], [.focus(false), .focus(true)], [.cancelMouse],
            [.scroll(by: 1), .scroll(by: -1)],
            [.resize(try liveSize(4, 3)), .resize(session.size)],
        ]
        for change in changes {
            let resumed = pressed.replay(change).state
            #expect(resumed.mouseAction(down) == .report(press), "\(change)")
            #expect(resumed.mouseAction(drag) == .ignored, "\(change)")
            #expect(resumed.mouseAction(up) == .ignored, "\(change)")
        }
        let unchanged = pressed.replay([
            .resize(session.size), .scroll(by: 0), .output(enable), .output("\u{1b}[?1003$p"),
        ])
        #expect(unchanged.state.mouseAction(up) == .report(release))
        #expect(pressed.mouseAction(up) == .report(release))
    }
}
