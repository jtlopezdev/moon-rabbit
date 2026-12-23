// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Synchronization
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismDeliversResetBetweenQueuedReportsOnTheMainActor() async {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        var changes = [[ProgramStatus.State]]()
        session.onEvent = { [weak session] event in
            if case .programStatusesChanged = event, let session {
                changes.append(session.attention.statuses.map(\.state))
            }
        }
        session.launch(shellFixture("IFS= read -r line"))
        let bytes = "\u{1b}]7501;state=blocked\u{7}\u{1b}c\u{1b}]7501;state=done\u{7}"
        // Keep the main actor until all three records have been queued.
        session.dataReceived(slice: Array(bytes.utf8)[...])
        #expect(changes.isEmpty)
        #expect(session.attention.statuses.isEmpty)
        await drainTerminalCallbacks()
        #expect(changes == [[.blocked], [], [.done]])
        #expect(session.attentionEpisodes[.resultReady] != nil)
    }

    @Test
    func prismCloseDiscardsQueuedResetAndLaterReports() async {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        session.launch(shellFixture("IFS= read -r line"))
        session.attention.receive(status: "state=blocked", job: nil)
        var changes = 0
        session.onEvent = { event in
            if case .programStatusesChanged = event { changes += 1 }
        }
        let bytes = "\u{1b}c\u{1b}]7501;state=done\u{7}"
        session.dataReceived(slice: Array(bytes.utf8)[...])
        #expect(session.attention.statuses.map(\.state) == [.blocked])
        session.close()
        await drainTerminalCallbacks()
        #expect(changes == 0)
        #expect(session.attention.statuses.isEmpty)
        #expect(session.attentionEpisodes.isEmpty)
    }

    @Test
    func prismOutputKeepsReaderStackDepthBounded() async throws {
        let output = PrismOutput()
        let depths = CallbackStackDepths()
        let bytes = Array(UInt8(0)..<128)
        let received = await deliverOneByteAtATime(bytes, through: output) {
            depths.record()
            return nil
        }
        output.stop()
        try depths.expectBoundedVariation(4, count: bytes.count)
        #expect(received == bytes)
    }

    @Test
    func prismOutputCanStopDuringForegroundSampling() async {
        let output = PrismOutput()
        defer { output.stop() }
        let samples = Mutex<[Bool]>([])
        let received = await deliverOneByteAtATime([1, 2], through: output) {
            // A read holding the storage lock would block stop until this wait expires.
            let stopped = DispatchSemaphore(value: 0)
            DispatchQueue.main.async {
                output.stop()
                stopped.signal()
            }
            let stoppedDuringRead = stopped.wait(timeout: .now() + 5) == .success
            samples.withLock { $0.append(stoppedDuringRead) }
            return nil
        }
        // Only the in-flight read has a snapshot. Later reads must skip sampling entirely.
        #expect(samples.withLock { $0 } == [true])
        #expect(received == [1])
    }

    private func deliverOneByteAtATime(
        _ bytes: [UInt8], through output: PrismOutput,
        read: @escaping @Sendable () -> TerminalForegroundJob?
    ) async
        -> [UInt8]
    {
        var received = [UInt8]()
        output.start(login: nil, read: read) { record in
            if case .event(.kitty(let part)) = record { received += part }
        }
        await withCheckedContinuation { finished in
            DispatchQueue.global().async {
                for byte in bytes {
                    output.receive([byte]) { part, _ in [.event(.kitty(Array(part)))] }
                }
                finished.resume()
            }
        }
        await withCheckedContinuation { finished in
            output.afterDelivery { finished.resume() }
        }
        return received
    }

    @Test
    func prismKeepsTheForegroundGroupAtOutputReceipt() async throws {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        let script = #"""
            set -m
            /bin/sh -c 'printf first; IFS= read -r command'
            /bin/sh -c 'printf second; IFS= read -r command'
            exit 0
            """#
        session.launch(
            ShellLaunchPlan(
                executable: "/bin/bash", arguments: ["-c", script], argumentZero: "bash",
                directory: "/private/tmp"))
        try await waitFor("first foreground job") { session.terminal.string.contains("first") }
        let first = try #require(session.process.foregroundJob())
        try #require(!first.isShell)
        session.dataReceived(slice: Array("\u{1b}]0;[ ! ] Action Required\u{7}".utf8)[...])
        session.send(Array("finish\n".utf8))
        try whileHoldingMainActor("next foreground group") {
            guard let next = session.process.foregroundJob() else { return false }
            return !next.isShell && next != first
        }
        let working = "\u{1b}]7501;state=working:app=codex\u{7}"
        session.dataReceived(slice: Array(working.utf8)[...])
        await drainTerminalCallbacks()
        #expect(session.attentionEpisodes[.needsInput] == nil)
    }

    private var burst: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty -echo
            printf 'A\033]0;ready\007'
            IFS= read -r key && [ "$key" = x ] || exit 2
            for c in B C D E F G H I J K L M N O P Q R S T U V W X Y Z; do
                printf %s "$c" || exit 3
                /bin/sleep 0.015
            done
            exit 7
            """#)
    }

    @Test
    func prismDrainsWhileTheWindowIsBusy() async throws {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        var exits = [Int32?]()
        session.onEvent = { [weak session] event in
            if case .titleChanged("ready") = event {
                session?.send([120, 13])
                // Hold the UI until the transport completes or times out.
                let deadline = ContinuousClock.now + .seconds(4)
                while session?.isRunning == true && ContinuousClock.now < deadline {
                    Thread.sleep(forTimeInterval: 0.01)
                }
                #expect(session?.isRunning == false)
            }
            if case .exited(let code) = event { exits.append(code) }
        }
        session.launch(burst)
        try await waitFor("drained child exit") { !exits.isEmpty }
        #expect(exits == [7])
        #expect(session.terminal.string.hasPrefix("ABCDEFGHIJKLMNOPQRSTUVWXYZ"))
    }
}
