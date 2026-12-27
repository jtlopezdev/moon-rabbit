// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Only an explicitly paired recipient has a client. Preparation may record
/// a submission boundary, but must not read messages or results.
@MainActor
protocol EvidenceClient: AnyObject {
    var name: String { get }
    var isCurrent: Bool { get }
    func prepare(_ approved: Data) async throws -> EvidenceSubmission
}

/// Called only for the separate Return following an unchanged insertion.
/// The client captures its own predecessor and the approved bytes.
typealias EvidenceSubmission = @MainActor () async throws -> any EvidenceRecord

/// A candidate is not proof of a match. Only Check or explicit navigation
/// may ask the client to validate the submission and load this exact record.
@MainActor
protocol EvidenceRecord {
    func read() async throws -> EvidenceResult
}
