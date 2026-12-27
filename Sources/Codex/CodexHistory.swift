// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// An ID-only observation of the private server. Codex can create a second
/// in-memory thread to title the first exchange. Never read its headers.
struct CodexHistory: Sendable {
    let endpoint: CodexEndpoint
    let binding: CodexBinding

    func previous(allowing known: Set<String>) async throws -> String? {
        try await endpoint.read { request in
            try request.requireThread(binding.thread, allowing: known)
            return try request.headers(binding.thread).beforeReview()
        }
    }

    /// Return can precede the client's first persisted header. Stop on the
    /// first unambiguous ID, even if the model is still working. Never request
    /// a message, command, preview or answer in this path.
    func following(_ previous: String?, allowing known: Set<String>) async throws
        -> (turn: String, loaded: Set<String>)
    {
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(previous == nil ? 350 : 100))
            let thread = binding.thread
            let (next, loaded) = try await endpoint.read { request in
                (try request.headers(thread).next(after: previous), try request.loaded())
            }
            guard loaded.contains(thread) else { throw EvidenceIssue.changed }
            guard let next else { continue }
            guard next.status == "completed" || next.status == "inProgress" else {
                throw EvidenceIssue.unfinished
            }
            guard loaded.isSubset(of: known) || (previous == nil && loaded.count == 2) else {
                throw EvidenceIssue.changed
            }
            return (next.id, loaded)
        }
        throw EvidenceIssue.mismatch
    }

    func read(_ grant: CodexGrant, allowing known: Set<String>) async throws -> EvidenceResult {
        guard grant.binding == binding else { throw EvidenceIssue.changed }
        return try await endpoint.read { request in
            try request.requireThread(binding.thread, allowing: known)
            try request.requireCompleted(grant)
            let result = try request.result(grant)
            try request.requireThread(binding.thread, allowing: known)
            return result
        }
    }
}

extension CodexRequest {
    func requireThread(_ root: String, allowing known: Set<String>) throws {
        let active = try loaded()
        guard active.contains(root), active.isSubset(of: known) else { throw EvidenceIssue.changed }
    }

    /// Ordinary requests may intervene. Skip them without loading their items.
    func requireCompleted(_ grant: CodexGrant) throws {
        var cursor: String?
        for _ in 0..<8 {
            let batch = try headers(grant.binding.thread, cursor: cursor)
            try batch.validate()
            if let turn = batch.data.first(where: { $0.id == grant.turn }) {
                guard turn.status == "completed" else { throw EvidenceIssue.unfinished }
                return
            }
            guard let next = batch.nextCursor, (1...1024).contains(next.utf8.count), next != cursor
            else { throw EvidenceIssue.mismatch }
            cursor = next
        }
        throw EvidenceIssue.limit
    }
}
