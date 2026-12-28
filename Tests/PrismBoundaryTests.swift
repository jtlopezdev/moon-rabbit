// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Synchronization
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func finalDrainReadsPendingBytesAndStopsAtAnIdleDescriptor() throws {
        // A pipe keeps one byte available after the deadline check, even on
        // systems where the kernel delays PTY exit until the last read.
        var pair: [Int32] = [-1, -1]
        try #require(pipe(&pair) == 0)
        defer {
            close(pair[0])
            close(pair[1])
        }
        try #require(fcntl(pair[0], F_SETFL, O_NONBLOCK) == 0)
        var byte: UInt8 = 66
        try #require(write(pair[1], &byte, 1) == 1)
        let stream = TerminalRead(fd: pair[0])
        let bytes = Mutex<[UInt8]>([])
        let receive: TerminalProcess.Receive = { part in bytes.withLock { $0 += part } }
        #expect(!stream.drain(until: .now(), receive: receive))
        #expect(bytes.withLock { $0.isEmpty })
        #expect(stream.drain(until: .now() + 1, receive: receive))
        #expect(bytes.withLock { $0 } == [66])
    }

    @Test
    func prismNeverPassesAnUnrelatedDescriptorToTheShell() async throws {
        let source = open("/dev/null", O_RDONLY)
        try #require(source >= 0)
        defer { close(source) }
        let fd = fcntl(source, F_DUPFD, 128)
        try #require(fd >= 128 && fcntl(fd, F_GETFD) == 0)
        defer { close(fd) }
        let probe = ShellProbe(makeSession: startupSession)
        defer { probe.session.close() }
        probe.session.launch(shellFixture("[ ! -e /dev/fd/\(fd) ] || exit 8; exit 19"))
        try await probe.waitForEnd()
        #expect(probe.endings == [.exited(19)])
    }

    @Test
    func prismCloseStopsTheUnwrittenTailOfAStalledPaste() async throws {
        let probe = ShellProbe(makeSession: startupSession)
        let session = try #require(probe.session as? PrismSession)
        defer { session.close() }
        // Do not read until close. A prefix already in the kernel can still arrive.
        let script = #"""
            /bin/stty raw -echo min 0 time 1 || exit 1
            count() {
                n=$(/bin/dd bs=4096 count=128 2>/dev/null | /usr/bin/wc -c)
                [ "$n" -lt 65536 ] || exit 8
                exit 19
            }
            trap count TERM
            printf ready
            while :; do /bin/sleep 0.01; done
            """#
        session.launch(shellFixture(script))
        try await waitFor("the stalled paste reader") { session.terminal.string.contains("ready") }
        try #require(session.send([UInt8](repeating: 120, count: 131_072)))
        try #require(session.process.sendCount == 1 && !session.writer.isIdle)
        try #require(session.close() != nil)
        try await probe.waitForEnd()
        #expect(probe.endings == [.exited(19)])
    }

    @Test
    func prismCoalescesOnlyConsecutiveBellsAcrossReadBoundaries() async throws {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        var events = [String]()
        session.sound = {}
        session.onEvent = {
            if case .bell = $0 { events.append("bell") }
            if case .titleChanged(let title) = $0 { events.append(title) }
        }
        session.launch(shellFixture("/bin/stty -echo; printf ready; IFS= read -r line"))
        try await waitFor("a quiet child") { session.terminal.string.contains("ready") }
        // The first BEL after T terminates the title. The next one must ring.
        let stream = Array("A\u{7}\u{7}B\u{7}\u{1b}]2;T\u{7}\u{7}\u{7}".utf8)
        for split in 0...stream.count {
            events = []
            session.dataReceived(slice: stream.prefix(split))
            await deliverAndWait(stream.dropFirst(split), in: session)
            #expect(events == ["bell", "bell", "T", "bell"])
        }
        events = []
        #expect(!session.admit(.bytes([120]), bracketed: true, idleOnly: false))
        await deliverAndWait([7], in: session)
        #expect(events.isEmpty)
        try #require(session.send([120]))
        await deliverAndWait([7], in: session)
        #expect(events == ["bell"])
    }

    private func deliverAndWait(_ bytes: ArraySlice<UInt8>, in session: PrismSession) async {
        session.dataReceived(slice: bytes)
        await withCheckedContinuation { done in
            session.output.afterDelivery { done.resume() }
        }
    }
}
