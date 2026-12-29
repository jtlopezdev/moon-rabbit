// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Synchronization
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func repeatedInputImmediatelyInvalidatesEachRecipientWithoutStatus() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let app = try HostedSwiftTerm(plan: rawInputReader(in: home))
        defer { app.close() }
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
