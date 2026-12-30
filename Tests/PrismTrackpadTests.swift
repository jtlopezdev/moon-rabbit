// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import MoonPrism
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismTrackpadDiscardsFractionsBetweenGestures() async throws {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        let view = session.terminal
        let minimum = view.minimumViewportSize
        view.setFrameSize(CGSize(width: minimum.width * 3, height: minimum.height * 2))
        session.launch(shellFixture(#"printf 'A\r\nB\r\nC'; read -r line"#))
        try await waitFor("history under the trackpad") { view.string == "B\nC" }
        let height = Int32(minimum.height)
        let version = session.sampleForFind().1
        let revision = view.displayedRevision
        try view.trackpad(height - 1, .began)
        try view.trackpad(0, .ended)
        try view.trackpad(2, .began)
        #expect(view.displayedRevision == revision && view.string == "B\nC")
        try view.trackpad(0, .cancelled)
        try view.trackpad(height - 1, .changed)
        #expect(session.sampleForFind().1 == version)
        #expect(view.displayedRevision == revision && view.string == "B\nC")
        try view.trackpad(1, .changed)
        #expect(view.string == "A\nB" && session.machine.scrolledBack == 1)
        try view.returnUsingFractionalLines(height: height)
        #expect(session.machine.scrolledBack == 0)
        try view.beginDuringMomentum(height: height)
        #expect(session.inputRevision == 0)
    }

    @Test
    func prismTrackpadRefusalLeavesPendingFindIntact() async throws {
        try await withHostedFindSplit { split in
            let session = split.human
            let view = session.terminal
            session.dataReceived(slice: Array("\u{1b}[?1000;1006h".utf8)[...])
            let gate = FindGate(view)
            defer { gate.restore(view) }
            split.findEvidence("ready", forward: true)
            try await gate.entered()
            try rejectMomentum(in: session)
            try await gate.resume(view)
            #expect(gate.decisions == [.apply] && gate.samples.count == 1)
            #expect(view.selectedPlainText == "ready")
        }
    }

    private func rejectMomentum(in session: PrismSession) throws {
        let view = session.terminal
        let prior = session.sampleForFind().1
        let revision = session.inputRevision
        var sounds = 0
        session.sound = { sounds += 1 }
        session.writer.close()
        try view.trackpad(Int32(view.minimumViewportSize.height) - 1, .began)
        try view.trackpad(0, .ended)
        #expect(view.liveFind?.pending == true && sounds == 0)
        try view.trackpad(1, momentum: .begin)
        #expect(sounds == 1 && session.inputRevision == revision)
        #expect(session.sampleForFind().1 == prior && session.process.sendCount == 0)
        #expect(view.liveFind?.pending == true)
    }

    @Test
    func prismTrackpadReportsOnTheLastPointOfEachRow() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        session.launch(rawInputReader(in: home))
        let view = session.terminal
        try await waitFor("the reader's final line feed") { session.machine.cursor?.row == 1 }
        session.dataReceived(slice: Array("\u{1b}[?1000;1006h".utf8)[...])
        var expected = Data()
        for (index, size) in (10...16).enumerated() {
            view.applyFont(NSFont.monospacedSystemFont(ofSize: CGFloat(size), weight: .regular))
            let height = Int(view.minimumViewportSize.height)
            let before = session.inputRevision
            try view.trackpad(1, .began)
            for _ in 2..<height { try view.trackpad(1, .changed) }
            #expect(session.inputRevision == before)
            try view.trackpad(1, .changed)
            #expect(session.inputRevision == before + 1, "Row height \(height)")
            try view.trackpad(0, .ended)
            // Several admissions can share one PTY write while an earlier write is active.
            expected.append(contentsOf: "\u{1b}[<64;1;1M".utf8)
            try await session.verifyRecordedInput(
                expected, writes: index + 1, at: home.appendingPathComponent("bytes"))
        }
    }

    @Test
    func prismTrackpadReplaysMomentumBeforeTheNextFrame() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        session.launch(rawInputReader(in: home))
        let view = session.terminal
        try await waitFor("the reader's final line feed") { session.machine.cursor?.row == 1 }
        let height = Int32(view.minimumViewportSize.height)
        try view.trackpad(height - 2, .began)
        try view.trackpad(0, .ended)
        let pending = session.sampleForFind().0
        let enable = Array((String(repeating: "\n", count: view.rows) + "Z\u{1b}[?1000;1006h").utf8)
        let (receipts, observations) = try deliverMomentum(session, height: height, enable: enable)
        #expect(receipts.map(\.admitted) == [false, true, true, false])
        let up = Array("\u{1b}[<64;1;1M".utf8)
        let down = Array("\u{1b}[<65;1;1M".utf8)
        let run = pending.replay(observations)
        #expect(run.wheelSteps == receipts.map(\.step))
        #expect(run.effects == [[], [], [.input(up)], [.input(down)], []])
        #expect(run.state.scrolledBack == 1 && session.machine.scrolledBack == 1)
        #expect(run.state.viewport() == session.machine.viewport() && !view.string.contains("Z"))
        try await session.verifyRecordedInput(
            Data(up + down), writes: 2, at: home.appendingPathComponent("bytes"))
    }

    private func deliverMomentum(_ session: PrismSession, height: Int32, enable: [UInt8]) throws
        -> ([PrismWheelReceipt], [LiveObservation])
    {
        let view = session.terminal
        let send = try #require(view.onWheel)
        var receipts = [PrismWheelReceipt]()
        var observations = [LiveObservation]()
        view.onWheel = {
            guard let receipt = send($0) else { return nil }
            receipts.append(receipt)
            observations.append(receipt.observation)
            return receipt
        }
        defer { view.onWheel = send }
        try view.trackpad(1, momentum: .begin)
        #expect(session.inputRevision == 0)
        observations.append(.output(enable))
        session.dataReceived(slice: enable[...])
        #expect(session.machine.wheelReport(lines: 1, column: 0, row: 0) == nil)
        let changed = try #require(CGMomentumScrollPhase(rawValue: 2))
        try view.trackpad(1, momentum: changed)
        #expect(session.inputRevision == 1)
        try view.trackpad(-height, momentum: .end)
        #expect(session.inputRevision == 2)
        try view.trackpad(height, .began, shift: true)
        #expect(session.inputRevision == 2)
        return (receipts, observations)
    }
}

extension PrismTerminalView {
    fileprivate func beginDuringMomentum(height: Int32) throws {
        try trackpad(height - 1, momentum: .begin)
        #expect(string == "B\nC")
        try trackpad(1, .began, momentum: .end)
        #expect(string == "B\nC")
        try trackpad(height - 1, .changed)
        #expect(string == "A\nB")
    }

    // Synthetic pixel events carry whole points. Line events also expose
    // signed 16.16 fractions through the public NSEvent conversion.
    fileprivate func returnUsingFractionalLines(height: Int32) throws {
        try trackpad(1 - height)
        try scrollFraction(-65_535)
        #expect(string == "A\nB")
        try scrollFraction(-1)
        #expect(string == "B\nC")
    }

    private func scrollFraction(_ units: Int) throws {
        let wheel = try #require(
            CGEvent(
                scrollWheelEvent2Source: nil, units: .line, wheelCount: 1,
                wheel1: 0, wheel2: 0, wheel3: 0))
        wheel.flags = []
        let delta = Double(units) / 65_536
        wheel.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: delta)
        let event = try #require(NSEvent(cgEvent: wheel))
        try #require(!event.hasPreciseScrollingDeltas && event.scrollingDeltaY == delta)
        scrollWheel(with: event)
    }

    fileprivate func trackpad(
        _ points: Int32, _ phase: CGScrollPhase? = nil,
        momentum: CGMomentumScrollPhase? = nil, shift: Bool = false
    ) throws {
        let wheel = try #require(
            CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                wheel1: points, wheel2: 0, wheel3: 0))
        wheel.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase?.rawValue ?? 0))
        wheel.setIntegerValueField(
            .scrollWheelEventMomentumPhase, value: Int64(momentum?.rawValue ?? 0))
        wheel.flags = shift ? .maskShift : []
        let event = try #require(NSEvent(cgEvent: wheel))
        try #require(event.hasPreciseScrollingDeltas && event.scrollingDeltaY == CGFloat(points))
        if phase == .began && momentum == .end {
            try #require(event.phase == .began && event.momentumPhase == .ended)
        }
        scrollWheel(with: event)
    }
}
