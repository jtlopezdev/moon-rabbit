// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftTerm
import Synchronization
import Testing

@testable import MoonRabbit

/// Trace only the synthetic recipient between Ask and the visible composer.
/// Codex requests cursor positions on resize. A PTY send count alone can't
/// distinguish those replies from a paste or an unintended keystroke.
final class AgentSmokeWrites: Sendable {
    private struct Trace {
        var recipient: ObjectIdentifier?
        var writes = [[UInt8]]()
    }

    private let trace = Mutex(Trace())

    @MainActor
    func attach(to session: PrismSession) {
        let identity = ObjectIdentifier(session)
        let send = session.process.makeSessionWriter()
        session.writer = PrismWriter(
            failed: { Issue.record("Synthetic PTY write failed") },
            submit: { bytes, complete in
                self.trace.withLock { value in
                    if value.recipient == identity { value.writes.append(bytes) }
                }
                let count = bytes.count
                send(bytes) { result in complete((try? result.get()) == count) }
            })
    }

    func begin(_ session: PrismSession) {
        trace.withLock { $0 = Trace(recipient: ObjectIdentifier(session)) }
    }

    var input: [[UInt8]] {
        trace.withLock { $0.writes }.filter { !Self.cursorReports($0) }
    }

    func finish() {
        trace.withLock { $0 = Trace() }
    }

    static func cursorReports(_ bytes: [UInt8]) -> Bool {
        String(decoding: bytes, as: UTF8.self).wholeMatch(
            of: /(?:\u{1b}\[[1-9][0-9]{0,2};[1-9][0-9]{0,3}R)+/) != nil
    }
}

extension TerminalWindowTests {
    @Test
    func smokeChecksDistinguishCursorReportsFromSubmissions() {
        let report = "\u{1b}[18;9R"
        #expect(AgentSmokeWrites.cursorReports(Array(report.utf8)))
        #expect(AgentSmokeWrites.cursorReports(Array((report + report).utf8)))
        for extra in [" ", "\r", "\n", "x", "\u{1b}[0;1R", "\u{1b}[200~", "\u{1b}[201~"] {
            #expect(!AgentSmokeWrites.cursorReports(Array((report + extra).utf8)))
            #expect(!AgentSmokeWrites.cursorReports(Array((extra + report).utf8)))
        }
    }
}
