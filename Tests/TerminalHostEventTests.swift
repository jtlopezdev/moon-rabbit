// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Dispatch
import SwiftTerm
import Synchronization

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func paneReceiverSurvivesAttentionSetupAndGetsEachEventInOrder() async throws {
        let terminal = LocalProcessTerminalView(frame: TerminalWindow.defaultContentRect)
        defer {
            terminal.terminate()
            _ = terminal.updateUiClosed()
        }
        let receiver = HostEventRecorder()
        terminal.setHostEventReceiver(receiver)
        let attention = TerminalProgramAttention(terminal: terminal) { nil }
        terminal.feed(text: "\u{1B}]0;Before launch\u{7}")
        #expect(receiver.events == [.title("Before launch")])
        #expect(attention.attentionEpisodes.isEmpty)
        terminal.startProcess(executable: "/bin/sh", args: ["-c", hostEventScript])
        try await terminal.expectVisibleLine("host-ready")
        #expect(terminal.programStatusRecords.isEmpty)
        for key in ["x", "x", "\n"] { terminal.send(txt: key) }
        try await terminal.expectVisibleLine("host-received")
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
        try await terminal.expectVisibleLine("receiver released")
        #expect(replacement.events == [.title("Retired")])
    }

    private func expectHostEventOrder(_ events: [TerminalHostEvent]) throws {
        try #require(events.count == 7)
        #expect(Array(events.prefix(2)) == [.title("Before launch"), .title("Fixture")])
        guard case .programStatus(.report(let status)) = events[2] else {
            Issue.record("Expected a decoded program status after the title")
            return
        }
        #expect(status.id == "fixture")
        #expect(status.state == .done)
        #expect(
            Array(events.dropFirst(3)) == [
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

extension TerminalWindowTests {
    @Test
    func repeatedInputImmediatelyInvalidatesEachRecipientWithoutStatus() async throws {
        let home = try temporaryHome()
        let app = try HostedSwiftTerm(plan: rawInputReader(in: home)).scoped()
        let terminal = try await readyInputReader(in: app.terminal)
        try #require(terminal.sessionStatuses.isEmpty)
        let first = try #require(terminal.inputTargets.snapshot())
        try #require(terminal.inputTargets.snapshot() === first)

        try app.host.typePrintableASCII("x")
        let second = try #require(terminal.inputTargets.snapshot())
        #expect(second !== first)
        try app.host.typePrintableASCII("x")
        let third = try #require(terminal.inputTargets.snapshot())
        #expect(third !== second)
        try await verifyPastedBytes(Data("xx".utf8), at: home.appending(path: "bytes"))
    }

    @Test
    func recipientInvalidationPrecedesAttentionAndPreservesItsRefreshDecision() throws {
        let job = TerminalForegroundJob(shellPID: getpid(), shellGroup: getpgrp(), group: getpgrp())
        let targets = TerminalInputTargets { job }
        let pending = try #require(targets.snapshot())
        let attention = RecipientObserver(targets: targets)
        let receiver = TerminalSessionHostEvents(targets: targets, attention: attention)
        #expect(receiver.receive(.title("Ready")))
        #expect(attention.observed === pending)
        #expect(!receiver.receive(.userInput))
        let next = try #require(targets.snapshot())
        #expect(next !== pending)
        #expect(attention.observed === next)
        #expect(receiver.receive(.programStatus(.clearActive)))
        #expect(attention.observed === next)
    }
}

private final class RecipientObserver: TerminalHostEventReceiver {
    private let targets: TerminalInputTargets
    private let target = Mutex<TerminalInputTarget?>(nil)

    init(targets: TerminalInputTargets) { self.targets = targets }

    var observed: TerminalInputTarget? { target.withLock { $0 } }

    func receive(_ event: TerminalHostEvent) -> Bool {
        let current = targets.snapshot()
        target.withLock { $0 = current }
        return event != .userInput
    }
}

extension TerminalWindowTests {
    @Test
    func oscObserversReceiveTheirOwnBoundedPrefixWithoutChangingOrder() async throws {
        let terminal = LocalProcessTerminalView(frame: TerminalWindow.defaultContentRect)
        defer { _ = terminal.updateUiClosed() }
        let short = OSCObserverProbe()
        let medium = OSCObserverProbe()
        let full = OSCObserverProbe()
        let one = terminal.observeOscEvents(codes: [99], payloadPrefixLimit: 4, short.record)
        let two = terminal.observeOscEvents(codes: [99], payloadPrefixLimit: 8, medium.record)
        let observeUnbounded = terminal.observeOscEvents(codes:_:)
        let all = observeUnbounded([99], full.record)
        defer { withExtendedLifetime([one, two, all]) {} }

        terminal.feedSender.feed(text: "\u{1B}]99;abcd\u{7}\u{1B}]99;abcdefghijk\u{1B}\\")
        try await waitFor("both reports to reach all OSC observers") { full.payloads.count == 2 }
        #expect(short.payloads == ["abcd", "abcde"])
        #expect(medium.payloads == ["abcd", "abcdefghi"])
        #expect(full.payloads == ["abcd", "abcdefghijk"])
        one.cancel()
        terminal.feedSender.feed(text: "\u{1B}]99;after cancel\u{7}")
        try await waitFor("the OSC observer fence") { full.payloads.count == 3 }
        #expect(short.payloads.count == 2)
        #expect(medium.payloads.last == "after can")
    }
}

private final class OSCObserverProbe: Sendable {
    private let recorded = Mutex<[String]>([])
    var payloads: [String] { recorded.withLock { $0 } }

    func record(_ event: TerminalOscEvent) {
        recorded.withLock { $0.append(String(decoding: event.payload, as: UTF8.self)) }
    }
}
