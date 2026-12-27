// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A printed reference, a PID and a run name cannot confer this authority.
struct CodexBinding: Equatable, Sendable {
    let generation: UUID
    let thread: String
    let directory: String
}

struct CodexGrant: Equatable, Sendable {
    let binding: CodexBinding
    let turn: String
    let approved: Data
}

struct CodexHeaders: Decodable, Sendable {
    struct Turn: Decodable {
        let id: String
        let status: String
        let itemsView: String
        let items: [Int]
        let error: String?
        let metadata: String?
    }

    let data: [Turn]
    let nextCursor: String?

    var predecessor: String? { data.first?.id }

    func beforeReview() throws -> String? {
        try validate()
        guard data.isEmpty || data.first?.status == "completed" else {
            throw EvidenceIssue.unfinished
        }
        return predecessor
    }

    /// Only one new turn with the observed predecessor can follow the paste.
    /// The header alone never proves what the client submitted.
    func next(after previous: String?) throws -> Turn? {
        try validate()
        guard let head = data.first, head.id != previous else { return nil }
        guard data.dropFirst().first?.id == previous,
            previous != nil || nextCursor == nil
        else { throw EvidenceIssue.changed }
        return head
    }

    func validate() throws {
        guard data.count <= 2, Set(data.map(\.id)).count == data.count,
            nextCursor == nil || data.count == 2
        else { throw EvidenceIssue.changed }
        for turn in data {
            guard Self.validID(turn.id), turn.itemsView == "notLoaded",
                turn.items.isEmpty, turn.error == nil, turn.metadata == nil
            else { throw EvidenceIssue.mismatch }
        }
    }

    static func validID(_ id: String) -> Bool {
        (1...128).contains(id.utf8.count)
            && id.utf8.allSatisfy { byte in
                switch byte {
                case 45, 48...57, 65...90, 95, 97...122: true
                default: false
                }
            }
    }
}
