// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func defaultBellCoalescesABurstWithoutFlashing() async throws {
        let session = try #require(
            startupSession(TerminalWindow.defaultContentRect) as? PrismSession)
        defer { session.close() }
        session.terminal.wantsLayer = true
        var events = [String]()
        session.sound = { events.append("sound") }
        session.onEvent = { event in
            if case .bell = event { events.append("bell") }
        }
        session.launch(shellFixture("printf ready; IFS= read -r line"))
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
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        let terminal = try #require(session.view as? LocalProcessTerminalView)
        let recorder = TerminalEventRecorder(session)
        terminal.processDelegate = recorder
        terminal.wantsLayer = true
        try #require(terminal.bellStyle.playsSound && !terminal.bellStyle.flashes)
        terminal.feed(text: "ready")
        await drainTerminalCallbacks()
        #expect(recorder.bells.isEmpty)
        try expectNoFlash(in: terminal)

        terminal.feed(text: String(repeating: "\u{7}", count: 64) + ">")
        #expect(recorder.bells.isEmpty)
        try expectNoFlash(in: terminal)
        terminal.eventQueue.drain()
        #expect(recorder.bells == [.sound])
        try expectNoFlash(in: terminal)
        await drainTerminalCallbacks()
        #expect(recorder.bells == [.sound])
        try expectNoFlash(in: terminal)
        #expect(terminal.visibleRowsText(0..<1) == ["ready>"])
        #expect(terminal.accessibilityValue() as? String == "ready>")
    }

    private func expectNoFlash(in terminal: LocalProcessTerminalView) throws {
        let layer = try #require(terminal.layer)
        #expect(layer.sublayers?.contains { $0.animation(forKey: "visualBell") != nil } != true)
    }
}
