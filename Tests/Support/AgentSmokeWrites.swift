// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Synchronization

@testable import MoonRabbit

/// Trace only the synthetic recipient during review, Check and a follow-up.
/// Codex requests cursor and focus reports. A PTY send count alone can't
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
        let process = session.process
        session.writer = PrismWriter(
            failed: { Issue.record("Synthetic PTY write failed") },
            submit: { bytes, complete in
                self.trace.withLock { value in
                    if value.recipient == identity { value.writes.append(bytes) }
                }
                process.write(bytes, complete: complete)
            })
    }

    func begin(_ session: PrismSession) {
        trace.withLock { $0 = Trace(recipient: ObjectIdentifier(session)) }
    }

    var input: [[UInt8]] {
        trace.withLock { $0.writes }.filter { !Self.automaticReports($0) }
    }

    func finish() {
        trace.withLock { $0 = Trace() }
    }

    static func automaticReports(_ bytes: [UInt8]) -> Bool {
        String(decoding: bytes, as: UTF8.self).wholeMatch(
            of: /(?:\u{1b}\[(?:[IO]|[1-9][0-9]{0,2};[1-9][0-9]{0,3}R))+/) != nil
    }
}

extension TerminalWindowTests {
    @Test
    func smokeChecksDistinguishCursorReportsFromSubmissions() {
        let cursor = "\u{1b}[18;9R"
        let focus = "\u{1b}[I"
        let blur = "\u{1b}[O"
        for report in [cursor, cursor + cursor, focus, blur, blur + cursor + focus] {
            #expect(AgentSmokeWrites.automaticReports(Array(report.utf8)))
            let input = [
                " ", "\r", "\n", "x", "\u{1b}[0;1R", "\u{1b}[200~", "\u{1b}[201~", "\u{1b}[A",
            ]
            for extra in input {
                #expect(!AgentSmokeWrites.automaticReports(Array((report + extra).utf8)))
                #expect(!AgentSmokeWrites.automaticReports(Array((extra + report).utf8)))
            }
        }
    }
}
