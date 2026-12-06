import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func titleAttentionUsesTheStatusCallbackAfterPublishingTheTitle() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        let terminal = try #require(session.view as? LocalProcessTerminalView)
        let recorder = TerminalEventRecorder(session)
        terminal.processDelegate = recorder
        defer { session.close() }

        session.launch(ProgramBadgeFixture.shell)
        terminal.send(txt: "codex-working\n")
        try await waitFor("the working report's callback") {
            recorder.events == [.attention(false)]
        }
        recorder.events.removeAll()
        terminal.send(txt: "codex-queued-question\n")
        try whileHoldingMainActor("mouse mode and the title to parse before delivery") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows)
                .contains { $0.hasPrefix("queued-question-parsed") }
        }
        await drainTerminalCallbacks()
        #expect(
            recorder.events == [
                .title("[ ! ] Action Required | Fixture question"), .attention(true),
            ])
        try await verifyCosmeticTitle(in: terminal, recorder: recorder)
        try await verifyQueuedTitleBurst(in: terminal, recorder: recorder)
        try await verifyCloseWithQueuedAttention(session, terminal: terminal)
    }

    private func verifyCosmeticTitle(
        in terminal: LocalProcessTerminalView, recorder: TerminalEventRecorder
    ) async throws {
        recorder.events.removeAll()
        terminal.send(txt: "codex-question-blink\n")
        let cosmetic = TerminalEventRecorder.Event.title("[ . ] Action Required | Fixture question")
        try await waitFor("the cosmetic title") { recorder.events.contains(cosmetic) }
        await drainTerminalCallbacks()
        #expect(recorder.events == [cosmetic])
    }

    private func verifyQueuedTitleBurst(
        in terminal: LocalProcessTerminalView, recorder: TerminalEventRecorder
    ) async throws {
        recorder.events.removeAll()
        terminal.send(txt: "codex-title-burst\n")
        try whileHoldingMainActor("the title burst to parse before UI delivery") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows)
                .contains { $0.hasPrefix("title-burst-parsed") }
        }
        await drainTerminalCallbacks()
        #expect(recorder.events.first == .title("Working"))
        #expect(recorder.events.filter(\.isAttention) == [.attention(false)])
        #expect(recorder.events.contains(.title("Working again")))
    }

    private func verifyCloseWithQueuedAttention(
        _ session: SwiftTermSession, terminal: LocalProcessTerminalView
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
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows)
                .contains { $0.hasPrefix("closing-question-parsed") }
        }
        let needsInput = session.programStatuses.contains(where: \.needsInput)
        #expect(needsInput)
        session.close()
        terminal.feed(text: "\u{1B}]7501;state=blocked:id=late\u{7}")
        #expect(terminal.programStatusRecords.isEmpty)
        await drainTerminalCallbacks()
        #expect(delivered.isEmpty)
    }
}
