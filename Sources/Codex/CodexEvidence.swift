// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Owned by this pairing only. IDs, the private server and the complete
/// approved message stay here. The reader only receives validated sources.
@MainActor
final class CodexEvidence: EvidenceClient {
    let name = "Codex"
    let history: CodexHistory
    private(set) var loaded: Set<String>
    private weak var pane: TerminalPane?
    private weak var server: CodexServer?

    init(history: CodexHistory, pane: TerminalPane, server: CodexServer) {
        self.history = history
        self.pane = pane
        self.server = server
        loaded = [history.binding.thread]
    }

    var isCurrent: Bool { pane?.codexServer === server && server?.running == true }

    func prepare(_ approved: Data) async throws -> EvidenceSubmission {
        let previous = try await history.previous(allowing: loaded)
        return { [self] in
            let next = try await history.following(previous, allowing: loaded)
            try Task.checkCancellation()
            guard isCurrent else { throw EvidenceIssue.changed }
            loaded.formUnion(next.loaded)
            let grant = CodexGrant(binding: history.binding, turn: next.turn, approved: approved)
            return Record(client: self, grant: grant)
        }
    }

    struct Record: EvidenceRecord {
        let client: CodexEvidence
        let grant: CodexGrant

        func read() async throws -> EvidenceResult {
            try await client.history.read(grant, allowing: client.loaded)
        }
    }
}
