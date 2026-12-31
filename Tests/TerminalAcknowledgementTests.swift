// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKitTesting

@testable import MoonRabbit

private let pendingPath = "'/tmp/path'"

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func identicalCursorBytesOnlyAcknowledgeWhenCommittedAsText(committed: Bool) async throws {
        let home = try temporaryHome()
        let fixture = try HostedPrism(plan: rawInputReader(in: home)).scoped()
        let host = try fixture.host
        let terminal = try await readyInputReader(in: fixture.terminal)
        let session = terminal.session
        let bytes = home.appending(path: "bytes")
        let pending = try #require(session.prepareFileInsertion())
        terminal.feed(text: "\u{1B}[3;5H\u{1B}]7501;state=done\u{7}")
        try await eventually(session.attentionEpisodes[.resultReady] != nil)
        let first = try #require(session.attentionEpisodes[.resultReady])
        let answer = "\u{1B}[3;5R"
        if committed { try typeCursorReply(in: host) } else { terminal.feed(text: "\u{1B}[6n") }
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

    private func typeCursorReply(in host: AppKitHost) throws {
        // A literal Escape in pasted text is rejected. Use the actual keys for these bytes.
        try host.pressKey(.escape)
        try host.typePrintableASCII("[3;5R")
    }

    private func finish(
        _ pending: TerminalFileInsertion, in terminal: PrismTerminalView, shouldSend: Bool
    ) {
        let sends = terminal.session.inputRevision
        pending(pendingPath)
        #expect(terminal.session.inputRevision == sends + (shouldSend ? 1 : 0))
    }

    private func expectResult(in session: PrismSession, episode: UInt64, acknowledged: Bool) {
        #expect(session.programStatuses.first?.isAcknowledged == acknowledged)
        #expect(session.attentionEpisodes[.resultReady] == (acknowledged ? nil : episode))
    }
}
