// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func defaultBellCoalescesABurstWithoutFlashing() async throws {
        let session = try #require(
            startupSession(TerminalWindow.defaultContentRect) as? PrismSession
        ).scoped()
        session.terminal.wantsLayer = true
        var events = [String]()
        session.sound = { events.append("sound") }
        session.onEvent = { event in
            if case .bell = event { events.append("bell") }
        }
        session.launch(.prompt("ready"))
        try await waitFor("the bell control") { session.terminal.string.hasPrefix("ready") }
        #expect(events.isEmpty)
        session.dataReceived(slice: Array((String(repeating: "\u{7}", count: 64) + ">").utf8)[...])
        try await waitFor("the complete burst") { session.terminal.string.hasPrefix("ready>") }
        #expect(events == ["sound", "bell"])
        let layer = try #require(session.terminal.layer)
        #expect(layer.sublayers?.contains { $0.animation(forKey: "visualBell") != nil } != true)
        session.dataReceived(slice: [7])
        try await waitFor("the next bell") { events.count >= 4 }
        #expect(events == ["sound", "bell", "sound", "bell"])
    }

    @Test
    func legacyBellCoalescesABurstWithoutFlashing() async throws {
        let session = PrismSession.child()
        let terminal = session.terminal
        let recorder = TerminalEventRecorder(session)
        terminal.wantsLayer = true
        try await session.launch(.prompt("ready"), until: "ready", for: "the first paint")
        #expect(recorder.bells == 0)
        try expectNoFlash(in: terminal)
        // Split the burst over reads and across a delivery turn.
        session.receive(String(repeating: "\u{7}", count: 32))
        #expect(recorder.bells == 0)
        try expectNoFlash(in: terminal)
        try await eventually(recorder.bells == 1)
        session.receive(String(repeating: "\u{7}", count: 32) + ">")
        try await terminal.expectVisibleLine("ready>")
        #expect(recorder.bells == 1)
        try expectNoFlash(in: terminal)
        #expect(terminal.accessibilityValue()?.hasPrefix("ready>") == true)
    }

    private func expectNoFlash(in terminal: PrismTerminalView) throws {
        let layer = try #require(terminal.layer)
        #expect(layer.sublayers?.contains { $0.animation(forKey: "visualBell") != nil } != true)
    }
}
