// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: MPL-2.0

struct LiveMouseTests {
    private let csi = "\u{1b}["
    private let down = LiveMouseSample(.press(.left), column: 2, row: 1)
    private let drag = LiveMouseSample(.drag(.left), column: 3, row: 1)
    private let up = LiveMouseSample(.release(.left), column: 3, row: 1)
    private let move = LiveMouseSample(.move, column: 0, row: 0)

    private func packet(_ report: String) -> LiveMouseAction {
        .report(Array((csi + "<" + report).utf8))
    }

    @Test(arguments: [
        (LiveMouseSample.Button.left, UInt8(32), "0;3;2M"),
        (.middle, 33, "1;3;2M"), (.right, 34, "2;3;2M"),
    ])
    func x10ReportsOnlyUnmodifiedPressCodes(
        button: LiveMouseSample.Button, code: UInt8, sgr: String
    ) throws {
        var child = try terminal(8, 2, showing: "\(csi)?9h")
        let press = LiveMouseSample(
            .press(button), column: 2, row: 1, modifiers: [.shift, .alt, .control])
        let legacy = LiveMouseAction.report([27, 91, 77, code, 35, 34])
        #expect(child.applyMouse(press, admitted: true) == legacy)
        #expect(child.mouseAction(.init(.drag(button), column: 4, row: 0)) == .ignored)
        #expect(child.mouseAction(.init(.release(button), column: 4, row: 0)) == .ignored)
        #expect(child.mouseAction(move) == .ignored)
        #expect(child.wheelReport(lines: -1, column: 2, row: 1) == nil)
        child.read("\(csi)?1006h")
        #expect(child.applyMouse(press, admitted: true) == packet(sgr))
        #expect(child.applyMouse(press, admitted: true) == packet(sgr))
        #expect(child.mouseAction(.init(.release(button), column: 2, row: 1)) == .ignored)
        child.read("\(csi)?9l")
        #expect(child.mouseAction(press) == .local)
    }

    @Test(arguments: [1000, 1002, 1003])
    func trackingDistinguishesButtonMotionFromPassiveMotion(_ mode: Int) throws {
        var child = try terminal(8, 3, showing: "\(csi)?1006;\(mode)h")
        let same = LiveMouseSample(.drag(.left), column: 2, row: 1, modifiers: .alt)
        #expect(child.mouseAction(move) == (mode == 1003 ? packet("35;1;1M") : .ignored))
        #expect(child.mouseAction(drag) == .ignored)
        #expect(child.mouseAction(up) == .ignored)
        #expect(child.applyMouse(down, admitted: true) == packet("0;3;2M"))
        #expect(child.mouseAction(move) == .ignored)
        #expect(child.mouseAction(same) == .ignored)
        let sent = child.applyMouse(drag, admitted: true)
        #expect(sent == (mode == 1000 ? .ignored : packet("32;4;2M")))
        #expect(child.mouseAction(drag) == .ignored)
        #expect(child.applyMouse(up, admitted: true) == packet("0;4;2m"))
        #expect(child.mouseAction(up) == .ignored)
        #expect(child.mouseAction(move) == (mode == 1003 ? packet("35;1;1M") : .ignored))
    }

    @Test(arguments: [
        (LiveMouseSample.Button.left, "28;4;1M", "60;4;2M", "28;4;2m"),
        (.middle, "29;4;1M", "61;4;2M", "29;4;2m"),
        (.right, "30;4;1M", "62;4;2M", "30;4;2m"),
    ])
    func sgrKeepsTheReleasedButtonAndAllModifiers(
        button: LiveMouseSample.Button, press: String, motion: String, release: String
    ) throws {
        var child = try terminal(4, 2, showing: "\(csi)?1002;1006h")
        func send(_ event: LiveMouseSample.Action, _ row: Int) -> LiveMouseAction {
            let sample = LiveMouseSample(
                event, column: .max, row: row, modifiers: [.shift, .alt, .control])
            return child.applyMouse(sample, admitted: true)
        }
        #expect(send(.press(button), .min) == packet(press))
        #expect(send(.drag(button), .max) == packet(motion))
        #expect(send(.release(button), .max) == packet(release))
    }

    @Test
    func legacyCoordinatesAreRawBytesAndCannotOverflowIntoControlCharacters() throws {
        var child = try terminal(1_000, 500, showing: "\(csi)?1003h")
        let far = LiveMouseSample(.move, column: .max, row: .max)
        #expect(child.applyMouse(far, admitted: true) == .report([27, 91, 77, 67, 255, 255]))
        #expect(child.mouseAction(.init(.move, column: 222, row: 222)) == .ignored)
        let start = LiveMouseSample(.press(.middle), column: 95, row: 94, modifiers: .control)
        #expect(child.applyMouse(start, admitted: true) == .report([27, 91, 77, 49, 128, 127]))
        let step = LiveMouseSample(.drag(.middle), column: 0, row: 0, modifiers: .shift)
        #expect(child.applyMouse(step, admitted: true) == .report([27, 91, 77, 69, 33, 33]))
        let end = LiveMouseSample(.release(.middle), column: 0, row: 1, modifiers: .alt)
        #expect(child.applyMouse(end, admitted: true) == .report([27, 91, 77, 43, 33, 34]))
        child.read("\(csi)?1006h")
        #expect(child.mouseAction(far) == packet("35;1000;500M"))
    }

    @Test
    func refusedMotionCanRetryButARefusedUpStillEndsThePhysicalGesture() throws {
        var child = try terminal(8, 2, showing: "\(csi)?1003;1006h")
        #expect(child.mouseAction(down) == packet("0;3;2M"))
        #expect(child.mouseAction(up) == .ignored)
        #expect(child.applyMouse(down, admitted: false) == packet("0;3;2M"))
        #expect(child.mouseAction(drag) == .ignored)
        child.applyMouse(down, admitted: true)
        let motion = packet("32;4;2M")
        #expect(child.applyMouse(drag, admitted: false) == motion)
        #expect(child.applyMouse(drag, admitted: true) == motion)
        #expect(child.applyMouse(drag, admitted: true) == .ignored)
        #expect(child.applyMouse(up, admitted: false) == packet("0;4;2m"))
        #expect(child.mouseAction(up) == .ignored)
        child.applyMouse(down, admitted: true)
        child.applyMouse(down, admitted: false)
        #expect(child.mouseAction(up) == .ignored)
    }

    @Test
    func overlappingButtonsAndWheelsLeaveEachOthersOwnershipIntact() throws {
        var child = try terminal(8, 2, showing: "\(csi)?1003;1006h")
        let right = LiveMouseSample(.press(.right), column: 1, row: 0)
        let release = LiveMouseSample(.release(.right), column: 2, row: 1)
        child.applyMouse(down, admitted: true)
        child.applyMouse(right, admitted: true)
        let wheel = LiveWheelSample(lines: -2, column: 4, row: 1, modifiers: .control)
        let step = child.applyWheel(wheel)
        #expect(step.action == .report(Array("\(csi)<81;5;2M\(csi)<81;5;2M".utf8)))
        #expect(child.applyMouse(up, admitted: true) == packet("0;4;2m"))
        #expect(child.mouseAction(move) == .ignored)
        #expect(child.applyMouse(release, admitted: true) == packet("2;3;2m"))
        #expect(child.mouseAction(move) == packet("35;1;1M"))
        child.read("\(csi)?1006l")
        let legacy = child.applyWheel(.init(lines: 1, column: 2, row: 1, modifiers: .alt))
        #expect(legacy.action == .report([27, 91, 77, 104, 35, 34]))
    }

    @Test
    func localSelectionSurvivesDisabledTrackingScrollbackAndExit() throws {
        var child = LiveSession(size: try liveSize(8, 2))
        #expect(child.mouseAction(down) == .local)
        try #require(child.start() == true)
        child.read("one\r\ntwo\r\nthree\(csi)?1006h")
        #expect(child.mouseAction(down) == .local)
        child.read("\(csi)?1003h")
        child.applyMouse(down, admitted: true)
        child.scroll(by: 1)
        #expect(child.mouseAction(down) == .local)
        #expect(child.mouseAction(drag) == .local)
        child.scroll(by: -1)
        #expect(child.mouseAction(up) == .ignored)
        #expect(child.mouseAction(down) == packet("0;3;2M"))
        try #require(child.end(.exited(0)) == true)
        #expect(child.mouseAction(down) == .local)
        try #require(child.close() == true)
        #expect(child.mouseAction(move) == .local)
    }
}
