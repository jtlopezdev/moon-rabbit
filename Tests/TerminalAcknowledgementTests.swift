// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

private let pendingPath = "'/tmp/path'"

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func identicalCursorBytesOnlyAcknowledgeWhenCommittedAsText(committed: Bool) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        let host = try AppKitHost(session.view)
        defer { host.close() }
        defer { session.close() }
        try host.byRole(.textArea).exactlyOne().focus()
        session.launch(rawInputReader(in: home))
        let terminal = try await readyInputReader(in: session.view)
        let bytes = home.appending(path: "bytes")
        let pending = try #require(session.prepareFileInsertion())
        terminal.feed(text: "\u{1B}[3;5H\u{1B}]7501;state=done\u{7}")
        let first = try #require(session.attentionEpisodes[.resultReady])
        let answer = "\u{1B}[3;5R"
        if committed { try host.insertText(answer) } else { terminal.feed(text: "\u{1B}[6n") }
        expectResult(in: session, episode: first, acknowledged: committed)
        // Revocation must be synchronous. A successful insertion would itself acknowledge.
        if committed { finish(pending, in: terminal, shouldSend: false) }
        try await verifyPastedBytes(Data(answer.utf8), at: bytes)
        expectResult(in: session, episode: first, acknowledged: committed)
        if !committed { finish(pending, in: terminal, shouldSend: true) }

        try host.typePrintableASCII("x")
        let expected = answer + (committed ? "" : pendingPath) + "x"
        try await verifyPastedBytes(Data(expected.utf8), at: bytes)
        try host.checkIsolation()
    }

    private func finish(
        _ pending: TerminalFileInsertion, in terminal: LocalProcessTerminalView, shouldSend: Bool
    ) {
        let sends = terminal.process.sendCount
        pending(pendingPath)
        #expect(terminal.process.sendCount == sends + (shouldSend ? 1 : 0))
    }

    private func expectResult(in session: SwiftTermSession, episode: UInt64, acknowledged: Bool) {
        #expect(session.programStatuses.first?.isAcknowledged == acknowledged)
        #expect(session.attentionEpisodes[.resultReady] == (acknowledged ? nil : episode))
    }
}
