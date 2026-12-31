// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func draftFocusDoesNotRaceTheWriteItCreates() async throws {
        let home = try temporaryHome()
        let transport = ControlledWrite()
        let session = PrismSession()
        session.writer = transport.writer(limit: 64)
        let plan = sharedForegroundReader(rawInputReader(in: home, bracketed: true))
        let app = try HostedCommandWindow(plan, makeSession: { _ in session }).scoped()
        try await session.terminal.expectVisibleLine("input-ready")
        try #require(app.window.firstResponder === session.terminal)
        session.setKeyboardFocus(false)
        session.receive("\u{1b}[?1004h")
        let revision = session.inputRevision
        let insert = session.withDraftFocus {
            // Uncovering the compact recipient resizes its PTY. The program
            // can request a cursor report before AppKit finishes moving focus.
            session.receive("\u{1b}[H\u{1b}[6n")
            session.setKeyboardFocus(true)
            return session.prepareSharedInsertion()
        }
        let submit = try #require(insert)
        #expect(session.inputRevision == revision)
        try #require(transport.writes == [Array("\u{1b}[1;1R\u{1b}[I".utf8)])
        try checkFocusConfirmation(session, transport: transport, submit: submit)
    }

    private func checkFocusConfirmation(
        _ session: PrismSession, transport: ControlledWrite, submit: @MainActor (String) -> Bool
    ) throws {
        // An earlier write is still in flight. No paste can queue behind it.
        session.withDraftFocus { #expect(!submit("early")) }
        transport.completions[0](true)
        session.setKeyboardFocus(false)
        try #require(transport.writes == [Array("\u{1b}[1;1R\u{1b}[I".utf8), [27, 91, 79]])
        transport.completions[1](true)
        session.withDraftFocus {
            session.setKeyboardFocus(true)
            #expect(submit("approved"))
        }
        let packet = Array("\u{1b}[I\u{1b}[200~approved\u{1b}[201~".utf8)
        try #require(
            transport.writes == [Array("\u{1b}[1;1R\u{1b}[I".utf8), [27, 91, 79], packet])
        transport.completions[2](true)
        #expect(!submit("again"))
    }
}

extension TerminalWindowTests {
    @Test
    func draftFocusChargesCapacityAndCannotHideAnotherWrite() throws {
        let transport = ControlledWrite()
        let writer = transport.writer(limit: 4)
        let focus: [UInt8] = [27, 91, 73]
        writer.withDraftFocus {
            #expect(writer.admit(focus, automaticReply: true))
            writer.drain()
            #expect(transport.writes.isEmpty)
            #expect(!writer.admit([1, 2], idleOnly: true))
        }
        try #require(transport.writes == [focus])
        transport.completions[0](true)
        writer.withDraftFocus {
            #expect(writer.admit(focus, automaticReply: true))
            #expect(writer.enqueue([3]))
            #expect(!writer.admit([4], idleOnly: true))
        }
        try #require(transport.writes == [focus, focus + [3]])
        transport.completions[1](true)
        #expect(writer.isIdle)
    }
}
