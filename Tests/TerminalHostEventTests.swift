import Dispatch
import SwiftTerm
import Synchronization
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func creatingAttentionLeavesTheSessionsReceiverInstalled() {
        let terminal = LocalProcessTerminalView(frame: TerminalWindow.defaultContentRect)
        defer { _ = terminal.updateUiClosed() }
        let receiver = HostEventRecorder()
        terminal.setHostEventReceiver(receiver)
        let attention = TerminalProgramAttention(terminal: terminal) { nil }
        terminal.feed(text: "\u{1B}]0;Fixture\u{7}")
        #expect(receiver.events == [.title("Fixture")])
        #expect(attention.attentionEpisodes.isEmpty)
    }

    @Test
    func paneReceiverGetsTitleStatusAndEachInputInOrder() async throws {
        let terminal = LocalProcessTerminalView(frame: TerminalWindow.defaultContentRect)
        defer {
            terminal.terminate()
            _ = terminal.updateUiClosed()
        }
        let receiver = HostEventRecorder()
        terminal.setHostEventReceiver(receiver)
        terminal.startProcess(executable: "/bin/sh", args: ["-c", hostEventScript])
        try await waitFor("the child to send its title and status") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains("host-ready")
        }
        #expect(terminal.programStatusRecords.isEmpty)
        for key in ["x", "x", "\n"] { terminal.send(txt: key) }
        try await waitFor("the child to receive the input and clear its status") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains("host-received")
        }
        try expectHostEventOrder(receiver.events)
    }

    @Test
    func replacingTheReceiverReleasesItOutsideTheParserLock() async throws {
        let terminal = LocalProcessTerminalView(frame: TerminalWindow.defaultContentRect)
        defer { _ = terminal.updateUiClosed() }
        let releasedOutsideLock = Mutex(false)
        let feed = terminal.feedSender
        terminal.setHostEventReceiver(
            ReleasingHostEventReceiver {
                let parsed = DispatchSemaphore(value: 0)
                DispatchQueue.global().async {
                    feed.feed(text: "\u{1B}]0;Retired\u{7}receiver released")
                    parsed.signal()
                }
                let received = parsed.wait(timeout: .now() + .seconds(2)) == .success
                releasedOutsideLock.withLock { $0 = received }
            })

        let replacement = HostEventRecorder()
        terminal.setHostEventReceiver(replacement)
        #expect(releasedOutsideLock.withLock { $0 })
        try await waitFor("the retired receiver's terminal output") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains(
                "receiver released")
        }
        #expect(replacement.events == [.title("Retired")])
    }

    private func expectHostEventOrder(_ events: [TerminalHostEvent]) throws {
        try #require(events.count == 6)
        #expect(events.first == .title("Fixture"))
        guard case .programStatus(.report(let status)) = events[1] else {
            Issue.record("Expected a decoded program status after the title")
            return
        }
        #expect(status.id == "fixture")
        #expect(status.state == .done)
        #expect(
            Array(events.dropFirst(2)) == [
                .userInput, .userInput, .userInput, .programStatus(.clear(id: "fixture")),
            ])
    }

    private var hostEventScript: String {
        #"""
        /bin/stty -echo || exit 1
        printf '\033]0;Fixture\007\033]7501;state=done:id=fixture\007host-ready\n'
        IFS= read -r input || exit 2
        [ "$input" = xx ] || exit 3
        printf '\033]7501;state=clear:id=fixture\007host-received\n'
        IFS= read -r finish
        """#
    }
}

private final class HostEventRecorder: TerminalHostEventReceiver {
    private let recorded = Mutex<[TerminalHostEvent]>([])

    var events: [TerminalHostEvent] { recorded.withLock { $0 } }

    func receive(_ event: TerminalHostEvent) -> Bool {
        recorded.withLock { $0.append(event) }
        return false
    }
}

private final class ReleasingHostEventReceiver: TerminalHostEventReceiver {
    private let onRelease: @Sendable () -> Void

    init(onRelease: @escaping @Sendable () -> Void) {
        self.onRelease = onRelease
    }

    func receive(_: TerminalHostEvent) -> Bool { false }

    deinit { onRelease() }
}
