// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Dispatch
import Synchronization

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func paneReceiverSurvivesAttentionSetupAndGetsEachEventInOrder() async throws {
        let session = PrismSession.child()
        let recorder = TerminalEventRecorder(session)
        session.receive("\u{1b}]0;Before launch\u{7}")
        #expect(recorder.events.isEmpty)
        try await session.launch(
            shellFixture(hostEventScript), until: "host-ready", for: "the reader")
        try await eventually(session.programStatuses.first?.id == "fixture")
        #expect(session.programStatuses.first?.state == .done)
        #expect(session.attentionEpisodes.isEmpty)
        #expect(recorder.events == [.title("Fixture")])

        for key in ["x", "x", "\n"] {
            let before = session.inputRevision
            try #require(session.sendText(key))
            #expect(session.inputRevision == before + 1)
        }
        try await session.terminal.expectVisibleLine("host-received")
        try await eventually(session.programStatuses.isEmpty)
        #expect(recorder.events == [.title("Fixture")])
    }

    @Test
    func replacingTheReceiverReleasesItOutsideTheParserLock() async throws {
        let output = PrismOutput()
        defer { output.close() }
        let releasedOutsideLock = Mutex(false)
        installReceiver(on: output) {
            let parsed = DispatchSemaphore(value: 0)
            DispatchQueue.global().async {
                output.receive([120]) { _, _ in [.title("Retired", nil)] }
                parsed.signal()
            }
            let received = parsed.wait(timeout: .now() + .seconds(2)) == .success
            releasedOutsideLock.withLock { $0 = received }
        }

        var titles = [String]()
        output.start(
            login: nil, read: { nil },
            deliver: { record in
                if case .title(let title, _) = record { titles.append(title) }
            })
        #expect(releasedOutsideLock.withLock { $0 })
        try await eventually(titles == ["Retired"])
    }

    private func installReceiver(on output: PrismOutput, onRelease: @escaping @Sendable () -> Void)
    {
        let receiver = ReleasingHostEventReceiver(onRelease: onRelease)
        output.start(login: nil, read: { nil }, deliver: { _ in withExtendedLifetime(receiver) {} })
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

private final class ReleasingHostEventReceiver: Sendable {
    private let onRelease: @Sendable () -> Void

    init(onRelease: @escaping @Sendable () -> Void) {
        self.onRelease = onRelease
    }

    deinit { onRelease() }
}

extension TerminalWindowTests {
    @Test
    func repeatedInputImmediatelyInvalidatesEachRecipientWithoutStatus() async throws {
        let home = try temporaryHome()
        let app = try HostedPrism(plan: rawInputReader(in: home)).scoped()
        let terminal = try await readyInputReader(in: app.terminal)
        try #require(terminal.sessionStatuses.isEmpty)
        let targets = terminal.session.targets
        let first = try #require(targets.snapshot())
        try #require(targets.snapshot() === first)

        try app.host.typePrintableASCII("x")
        let second = try #require(targets.snapshot())
        #expect(second !== first)
        try app.host.typePrintableASCII("x")
        let third = try #require(targets.snapshot())
        #expect(third !== second)
        try await verifyPastedBytes(Data("xx".utf8), at: home.appending(path: "bytes"))
    }

    @Test
    func recipientInvalidationPrecedesAttentionAndPreservesItsRefreshDecision() async throws {
        let session = PrismSession.child()
        try await session.launch(.prompt("ready"), until: "ready", for: "the input target")
        let targets = session.targets
        let pending = try #require(targets.snapshot())
        var observed = [TerminalInputTarget?]()
        session.onEvent = { event in
            if case .programStatusesChanged = event { observed.append(targets.snapshot()) }
        }
        session.receive("\u{1b}]0;Ready\u{7}\u{1b}]7501;state=done\u{7}")
        try await eventually(observed.count == 1)
        #expect(observed[0] === pending)
        try #require(session.sendText("x"))
        let next = try #require(targets.snapshot())
        #expect(next !== pending)
        try #require(observed.count == 2)
        #expect(observed[1] === next)
        session.receive("\u{1b}]7501;state=clear\u{7}")
        try await eventually(session.programStatuses.isEmpty)
        #expect(observed.count == 2 && targets.snapshot() === next)
    }

    @Test
    func oscObserversReceiveTheirOwnBoundedPrefixWithoutChangingOrder() async throws {
        let session = PrismSession.child()
        try await session.launch(.prompt("ready"), until: "ready", for: "the OSC reader")
        var payloads = [[UInt8]]()
        session.output.start(
            login: nil, read: { nil },
            deliver: { record in
                if case .event(.kitty(let bytes)) = record { payloads.append(bytes) }
            })
        let oversized = String(repeating: "x", count: 6_000)
        // The Kitty assembler needs the first overflow byte to reject the entire message.
        session.receive("\u{1b}]99;abcd\u{7}\u{1b}]99;" + oversized)
        session.receive("\u{1b}\\\u{1b}]99;end\u{7}")
        #expect(payloads.isEmpty)
        try await eventually(payloads.count == 3)
        let limit = KittyNotificationFragment.payloadPrefixLimit + 1
        #expect(
            payloads == [
                Array("abcd".utf8), Array(oversized.utf8.prefix(limit)), Array("end".utf8),
            ])
        session.output.stop()
        session.receive("\u{1b}]99;after cancel\u{7}")
        await drainTerminalCallbacks()
        #expect(payloads.count == 3)
    }
}
