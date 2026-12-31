// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func titleAttentionUsesTheStatusCallbackAfterPublishingTheTitle() async throws {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        let terminal = try #require(session.view as? PrismTerminalView)
        let recorder = TerminalEventRecorder(session)
        defer { session.close() }

        session.launch(ProgramBadgeFixture.shell)
        try await terminal.sendLine(
            "codex-working", until: session.programStatuses.first?.state == .working)
        #expect(recorder.events.isEmpty)
        recorder.events.removeAll()
        terminal.send(txt: "codex-queued-question\n")
        try whileHoldingMainActor("mouse mode and the title to parse before delivery") {
            terminal.parsedText.contains("queued-question-parsed")
        }
        try await eventually(recorder.events.count == 2)
        #expect(
            recorder.events == [
                .title("[ ! ] Action Required | Fixture question"), .attention(true),
            ])
        try await verifyCosmeticTitle(in: terminal, recorder: recorder)
        try await verifyQueuedTitleBurst(in: terminal, recorder: recorder)
        try await verifyCloseWithQueuedAttention(session, terminal: terminal)
    }

    private func verifyCosmeticTitle(
        in terminal: PrismTerminalView, recorder: TerminalEventRecorder
    ) async throws {
        recorder.events.removeAll()
        terminal.send(txt: "codex-question-blink\n")
        let cosmetic = TerminalEventRecorder.Event.title("[ . ] Action Required | Fixture question")
        try await waitFor("the cosmetic title") { recorder.events.contains(cosmetic) }
        await drainTerminalCallbacks()
        #expect(recorder.events == [cosmetic])
    }

    private func verifyQueuedTitleBurst(
        in terminal: PrismTerminalView, recorder: TerminalEventRecorder
    ) async throws {
        recorder.events.removeAll()
        terminal.send(txt: "codex-title-burst\n")
        try whileHoldingMainActor("the title burst to parse before UI delivery") {
            terminal.parsedText.contains("title-burst-parsed")
        }
        try await eventually(recorder.events.count == 6)
        #expect(
            recorder.events == [
                .title("Working"), .attention(false), .title("[ ! ] Action Required"),
                .attention(true), .title("Working again"), .attention(false),
            ])
    }

    private func verifyCloseWithQueuedAttention(
        _ session: PrismSession, terminal: PrismTerminalView
    ) async throws {
        var delivered: [TerminalSessionEvent] = []
        session.onEvent = { event in
            switch event {
            case .titleChanged, .programStatusesChanged: delivered.append(event)
            default: break
            }
        }
        terminal.send(txt: "codex-close-question\n")
        try whileHoldingMainActor("the last title to request attention") {
            terminal.parsedText.contains("closing-question-parsed")
        }
        let needsInput = session.programStatuses.contains(where: \.needsInput)
        #expect(!needsInput)
        session.close()
        session.receive("\u{1B}]7501;state=blocked:id=late\u{7}")
        #expect(session.programStatuses.isEmpty)
        await drainTerminalCallbacks()
        #expect(delivered.isEmpty)
    }

    @Test
    func titleBurstsCoalesceUntilTheSessionCloses() async throws {
        let session = CompositionSession(frame: .zero)
        var titles: [String] = []
        func record(_ pane: TerminalPane, event: TerminalPaneNotification) {
            guard case .contextChanged = event else { return }
            titles.append(pane.tabTitle(homeDirectory: "/").label)
        }
        let owner = TerminalWindowController(session: session, notify: record)
        let window = try #require(owner.terminalWindow)
        defer { owner.close() }
        session.launch(directoryTitleFixture)
        let before = window.title
        for name in ["First", "Second", "Last"] { session.onEvent?(.titleChanged(name)) }
        #expect(titles == ["First", "Second", "Last"])
        #expect(window.title == before)
        await drainTerminalCallbacks()
        #expect(window.title == "Last")
        #expect(window.tab.attributedTitle?.string == "Last")
        #expect(window.accessibilityTitle() == "Last")
        session.onEvent?(.titleChanged("Next"))
        await drainTerminalCallbacks()
        #expect(window.title == "Next")
        session.onEvent?(.titleChanged("Queued"))
        owner.closeSession()
        await drainTerminalCallbacks()
        #expect(window.title == "Next")
    }

    @Test
    func focusAndExitSupersedePendingTitles() async throws {
        let left = CompositionSession(frame: .zero)
        let right = CompositionSession(frame: .zero)
        let owner = TerminalWindowController(session: left)
        let window = try #require(owner.terminalWindow).scoped()
        left.launch(directoryTitleFixture)
        left.onEvent?(.titleChanged("Left"))
        owner.split(.right, plan: directoryTitleFixture) { _ in right }
        right.onEvent?(.titleChanged("Right"))
        try #require(window.makeFirstResponder(left.view))
        #expect(window.title == "Left")
        await drainTerminalCallbacks()
        #expect(window.title == "Left")
        left.onEvent?(.titleChanged("Before exit"))
        left.exit(7)
        let ended = "Moon Rabbit — Shell exited (status 7)"
        #expect(window.title == ended)
        await drainTerminalCallbacks()
        #expect(window.title == ended)
    }
}
