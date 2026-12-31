// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func closingTheTerminalDiscardsQueuedFrameEffects() async throws {
        let app = try HostedCommandWindow(.prompt("'shown'")).scoped()
        let terminal = app.controller.terminal
        try await terminal.expectVisibleLine("shown")
        let session = terminal.session
        let revision = try #require(terminal.displayedRevision)
        let displayed = terminal.string
        let recorder = TerminalEventRecorder(session)
        session.dataReceived(slice: Array("queued\u{1b}]0;changed\u{7}".utf8)[...])
        try #require(session.sampleForFind().0.export().contains("shownqueued"))
        #expect(terminal.displayedRevision == revision)
        session.close()
        await drainTerminalCallbacks()
        #expect(terminal.displayedRevision == revision)
        #expect(terminal.string == displayed)
        // The shell exit can update the window title while the queue drains.
        // A rejected OSC must never reach the host, even transiently.
        #expect(recorder.events.isEmpty)
        #expect(!app.window.title.contains("changed"))
        #expect(terminal.onInput == nil)
    }

    @Test
    func closingTheTerminalReleasesTheViewBeforeFrameDelivery() async throws {
        weak var view: PrismTerminalView?
        weak var owner: PrismSession?
        weak var output: PrismOutput?
        let held = try autoreleasepool {
            let session = PrismSession(frame: TerminalWindow.defaultContentRect)
            view = session.terminal
            owner = session
            output = session.output
            session.launch(.waitingForInput)
            session.dataReceived(slice: Array("frame to finish after close".utf8)[...])
            try #require(session.sampleForFind().0.export().contains("frame to finish"))
            session.close()
            return session.pendingDraw()
        }
        #expect(owner == nil)
        #expect(output != nil)
        await drainTerminalCallbacks()
        // Let AppKit release its temporary layout references while keeping
        // the production draw callback alive until after both weak checks.
        try await eventually(view == nil && output == nil)
        held()
    }
}
