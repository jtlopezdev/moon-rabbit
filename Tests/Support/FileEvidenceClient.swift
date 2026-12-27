// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

@testable import MoonRabbit

/// A test-only client with neither Codex turn strings nor commands. The index
/// is a predecessor in this fixture's append-only journal. Even identical
/// inputs and identical outputs have separate records.
@MainActor
final class FileEvidenceClient: EvidenceClient {
    struct Entry {
        let approved: Data
        let answer: String
        var files: [String]
        var text = "policy\nlimit = 25\n"
        var complete = true
    }

    let name = "Files"
    var isCurrent = true
    var entries: [Entry] = []
    private(set) var observed = [Int]()
    private(set) var reads = [Int]()
    private(set) var preparations = [Data]()
    var beforeRead: (@MainActor () async -> Void)?

    func prepare(_ approved: Data) async throws -> EvidenceSubmission {
        let start = entries.count
        preparations.append(approved)
        return { [self] in
            guard isCurrent, entries.count == start + 1 else { throw EvidenceIssue.changed }
            observed.append(start)
            return Record(owner: self, index: start, approved: approved)
        }
    }

    private struct Record: EvidenceRecord {
        let owner: FileEvidenceClient
        let index: Int
        let approved: Data

        func read() async throws -> EvidenceResult {
            guard owner.isCurrent else { throw EvidenceIssue.changed }
            owner.reads.append(index)
            await owner.beforeRead?()
            guard owner.entries.indices.contains(index) else { throw EvidenceIssue.changed }
            let entry = owner.entries[index]
            guard entry.approved == approved, Set(entry.files).count == entry.files.count
            else { throw EvidenceIssue.mismatch }
            guard entry.complete else { throw EvidenceIssue.unfinished }
            return EvidenceResult(
                answer: entry.answer,
                sources: entry.files.map {
                    EvidenceSource(
                        id: .init($0), label: $0, output: entry.text, command: nil)
                })
        }
    }
}
