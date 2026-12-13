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
            startupSession(TerminalWindow.defaultContentRect) as? SwiftTermSession)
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
