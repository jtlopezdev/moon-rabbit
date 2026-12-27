// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

enum EvidenceIssue: String, Error {
    case unavailable = "Can’t reach this {client} session. Use the transcript."
    case changed = "{client} changed. Pair again to check new results."
    case unfinished = "Wait for {client} to finish and try again."
    case unsubmitted = "Submit or edit the paste in {client} first."
    case full = "16 pastes kept. Close a draft or use Copy."
    case limit = "Too large to check. Use the {client} transcript."
    case mismatch = "Can’t match this result. Use the {client} transcript."

    func message(for client: String) -> String {
        rawValue.replacingOccurrences(of: "{client}", with: client)
    }
}
