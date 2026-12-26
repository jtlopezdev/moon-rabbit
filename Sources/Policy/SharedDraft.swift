// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The excerpt is immutable for the life of the reading. Even reverting a
/// question after an edit requires a fresh review.
struct SharedDraft {
    let excerpt: SharedExcerpt
    let question: String
    let revision: UInt64
    let run: Int?

    init(excerpt: SharedExcerpt, question: String, revision: UInt64, run: Int? = nil) {
        self.excerpt = excerpt
        self.question = question
        self.revision = revision
        self.run = run
    }

    var prefix: String { excerpt.prefix(question: question, run: run) }
    var prompt: String { excerpt.prompt(question: question, run: run) }

    /// Avoid renumbering the frozen text on each edit. Admission still checks the actual bytes.
    var pasteByteCount: Int {
        prefix.utf8.count + excerpt.numberedByteCount + TerminalPastePolicy.framingBytes
    }

    var sizeIssue: DraftInsertionIssue? {
        let bytes = pasteByteCount
        if run != nil && bytes > 16_384 { return .overCheckLimit }
        return bytes > TerminalPastePolicy.inputByteLimit ? .tooLarge : nil
    }

    var fitsForInsertion: Bool { sizeIssue == nil }

    func matches(question: String, revision: UInt64) -> Bool {
        self.revision == revision && self.question.utf8.elementsEqual(question.utf8)
    }
}

enum DraftInsertionIssue: Error, Equatable {
    case disconnected, history, unbracketed, busy, unfocused, composing, tooLarge, overCheckLimit,
        unsafe

    var shortMessage: String {
        switch self {
        case .disconnected: "Job changed"
        case .history: "Return to Live"
        case .unbracketed: "No bracketed paste"
        case .busy: "Input busy"
        case .unfocused: "Review again"
        case .composing: "Finish typing"
        case .tooLarge: "Over 1 MiB"
        case .overCheckLimit: "Over 16 KiB"
        case .unsafe: "Unsafe paste"
        }
    }

    var message: String {
        switch self {
        case .disconnected: "Job changed. Choose a pane again."
        case .history: "Return to Live in the receiving pane."
        case .unbracketed: "This job needs bracketed paste."
        case .busy: "Wait for input to finish. Review again."
        case .unfocused: "Focus the receiving pane and review again."
        case .composing: "Finish composing in the receiving pane."
        case .tooLarge: "Over 1 MiB. Shorten or Ask with fewer lines."
        case .overCheckLimit: "Over 16 KiB for Check. Shorten or use Copy."
        case .unsafe: "Can’t paste this text safely."
        }
    }
}

/// Readiness can change between review and confirmation. This snapshot is
/// advisory. The input owner must still recheck the live job and writer.
struct DraftDestination {
    let current: Bool
    let live: Bool
    let bracketed: Bool
    let idle: Bool
    let focused: Bool
    let composing: Bool

    var issue: DraftInsertionIssue? {
        guard current else { return .disconnected }
        guard live else { return .history }
        guard bracketed else { return .unbracketed }
        guard idle else { return .busy }
        guard focused else { return .unfocused }
        return composing ? .composing : nil
    }

    static func paste(_ text: String, controls: Set<UInt8>?, limit: Int)
        -> Result<[UInt8], DraftInsertionIssue>
    {
        guard text.utf8.count <= limit else { return .failure(.tooLarge) }
        guard let controls,
            let paste = TerminalPastePolicy.prepare(text, bracketed: true, controls: controls),
            !paste.needsApproval
        else { return .failure(.unsafe) }
        guard paste.bytes.count <= limit else { return .failure(.tooLarge) }
        return .success(paste.bytes)
    }
}
