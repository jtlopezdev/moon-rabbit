// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Interpret the attention fields used by Moon Rabbit. Never treat a
/// terminal reply as a user acknowledgement.
@MainActor
final class PrismAttention {
    private var state = ProgramAttentionState()
    var statuses: [ProgramStatus] { state.statuses }
    private(set) var episodes = AttentionEpisodes()
    private(set) var pendingPoll: Task<Void, Never>?
    var changed: (() -> Void)?

    deinit { pendingPoll?.cancel() }

    func receive(title: String, job: TerminalForegroundJob?) {
        let requiresAction = ProgramAttention.codexTitleRequiresAction(title)
        update(state.receivingTitle(requiresAction: requiresAction, foregroundJob: job))
    }

    func receive(status: String, job: TerminalForegroundJob?) {
        guard let report = PrismStatusReport(status) else { return }
        if report.state == "clear" {
            update(state.clearingStatus(id: report.id))
        } else if let value = Self.states[report.state] {
            let status = ProgramStatus(
                id: report.id, state: value, isAcknowledged: false, app: report.app)
            update(state.receivingStatus(status, foregroundJob: job))
        }
    }

    enum Boundary: Sendable {
        case prompt, reset
    }

    func receive(_ boundary: Boundary) {
        switch boundary {
        case .prompt: update(state.clearingActiveStatuses())
        case .reset: update(state.clearingStatus(id: ""))
        }
    }

    private static let states: [String: ProgramStatus.State] = [
        "blocked": .blocked, "done": .done, "working": .working, "idle": .idle, "error": .error,
    ]

    func acknowledge() {
        if let next = state.acknowledgingResult() { update(next) }
    }

    private func update(_ next: ProgramAttentionState) {
        state = next
        let prior = episodes
        episodes = episodes.observing(state.statuses)
        if !state.jobs.isEmpty && pendingPoll == nil { watch() }
        if episodes != prior { changed?() }
    }

    private func watch() {
        pendingPoll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let self else { return }
                if !poll() {
                    pendingPoll = nil
                    return
                }
            }
        }
    }

    func poll() -> Bool {
        for (job, revisions) in state.jobs where job.hasExited {
            update(state.clearingStatusReports(revisions: revisions))
        }
        return !state.jobs.isEmpty
    }

    func stop(keepingResult: Bool = false) {
        pendingPoll?.cancel()
        pendingPoll = nil
        // The exited pane still displays the result. Preserve its episode
        // without keeping a job, title or pending question alive.
        if keepingResult, let result = statuses.first(where: \.hasReadyResult) {
            state = ProgramAttentionState().receivingStatus(result)
            episodes = episodes.observing(state.statuses)
        } else {
            state = ProgramAttentionState()
            episodes = AttentionEpisodes()
        }
    }
}

// Validate the full OSC 7501 report before changing any records, including
// for a clear. Only an omitted id can refer to the root.
private struct PrismStatusReport {
    private(set) var id = ""
    private(set) var state = ""
    private(set) var app: String?

    private static let whitespace = CharacterSet(charactersIn: " \t\n\u{b}\u{c}\r")
    private static let limits = ["id": 128, "app": 32, "title": 256, "msg": 2_732]
    private static let segment = Set(
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.+-".utf8)
    private static let allowed = segment.union(",/=".utf8)

    init?(_ body: String) {
        guard body.utf8.count <= 4_087 else { return nil }
        for pair in body.utf8.split(separator: UInt8(ascii: ":")) {
            guard let equal = pair.firstIndex(of: UInt8(ascii: "=")) else { continue }
            let key = String(decoding: pair[..<equal], as: UTF8.self)
                .trimmingCharacters(in: Self.whitespace)
            let value = String(decoding: pair[pair.index(after: equal)...], as: UTF8.self)
                .trimmingCharacters(in: Self.whitespace)
            guard accept(key, value) else { return nil }
        }
    }

    private mutating func accept(_ key: String, _ value: String) -> Bool {
        guard key.utf8.count <= 16 else { return false }
        guard key.utf8.allSatisfy({ (97...122).contains($0) }) else { return true }
        guard value.utf8.count <= Self.limits[key, default: .max] else { return false }
        if key == "id" {
            id = value
            let parts = value.split(separator: "/", omittingEmptySubsequences: false)
            return (1...8).contains(parts.count) && parts.allSatisfy(Self.isSegment)
        }
        return store(key, value)
    }

    private static func isSegment(_ value: Substring) -> Bool {
        (1...32).contains(value.utf8.count) && value.utf8.allSatisfy(segment.contains)
    }

    private mutating func store(_ key: String, _ value: String) -> Bool {
        guard value.utf8.allSatisfy(Self.allowed.contains) else { return true }
        switch key {
        case "state": state = value
        case "app": app = Self.isSegment(value[...]) ? value : nil
        case "title", "msg": return Self.validText(value, limit: key == "title" ? 192 : 2_048)
        default: break
        }
        return true
    }

    // Padding can be omitted. Round-tripping rejects nonzero unused bits.
    private static func validText(_ value: String, limit: Int) -> Bool {
        var padded = value
        if !value.contains("=") {
            padded += String(repeating: "=", count: (4 - value.utf8.count % 4) % 4)
        }
        guard let bytes = Data(base64Encoded: padded), bytes.count <= limit,
            bytes.base64EncodedString() == padded,
            let text = String(validating: bytes, as: UTF8.self)
        else { return false }
        return !text.unicodeScalars.contains { $0.properties.generalCategory == .control }
    }
}
