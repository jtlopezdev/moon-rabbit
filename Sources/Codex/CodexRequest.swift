// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Synchronization

/// One short-lived, read-only connection. No subscription, thread resume,
/// turn submission or access to the user's ordinary app server.
final class CodexRequest {
    final class Cancellation: Sendable {
        let stopped = Mutex(false)
    }

    private let socket: CodexSocket
    private let cancellation: Cancellation
    private var next = 0

    init(_ file: FileHandle, cancellation: Cancellation) throws {
        socket = try CodexSocket(file)
        self.cancellation = cancellation
        let info = ["name": "moon-rabbit", "version": "1"]
        let _: Welcome = try call(
            "initialize", ["clientInfo": info, "capabilities": Self.readOnlyCapabilities])
        try socket.send(Data(#"{"method":"initialized","params":{}}"#.utf8))
    }

    private struct Welcome: Decodable {
        let userAgent: String
    }

    private struct Reply<Payload: Decodable>: Decodable {
        let id: Int
        let result: Payload?
        let error: Failure?
    }

    private struct Failure: Decodable, Error {
        let code: Int
        let message: String
    }

    private func call<T: Decodable>(
        _ method: String, _ params: [String: Any], budget: Int = 8192
    ) throws -> T {
        try response(method, params, budget: budget).value
    }

    private func response<T: Decodable>(
        _ method: String, _ params: [String: Any], budget: Int
    ) throws -> (value: T, bytes: Int) {
        guard !cancellation.stopped.withLock({ $0 }) else { throw CancellationError() }
        next += 1
        let request: [String: Any] = ["id": next, "method": method, "params": params]
        try socket.send(JSONSerialization.data(withJSONObject: request))
        let packet = try socket.receive(limit: budget)
        let reply = try JSONDecoder().decode(Reply<T>.self, from: packet)
        guard reply.id == next else { throw EvidenceIssue.mismatch }
        if let error = reply.error { throw error }
        guard let result = reply.result else { throw EvidenceIssue.mismatch }
        return (result, packet.count)
    }

    private struct Threads: Decodable {
        let data: [String]
        let nextCursor: String?
    }

    func loaded() throws -> Set<String> {
        let threads: Threads = try call("thread/loaded/list", ["limit": 4])
        let ids = Set(threads.data)
        guard threads.nextCursor == nil, ids.count == threads.data.count,
            ids.allSatisfy(CodexHeaders.validID)
        else { throw EvidenceIssue.changed }
        return ids
    }

    func headers(_ thread: String, cursor: String? = nil) throws -> CodexHeaders {
        var params: [String: Any] = ["threadId": thread, "limit": 2, "itemsView": "notLoaded"]
        if let cursor { params["cursor"] = cursor }
        do {
            return try call("thread/turns/list", params)
        } catch let error as Failure {
            // The fresh TUI has an ID before it has a persisted history.
            guard error.code == -32600,
                error.message
                    == "thread \(thread) is not materialized yet; thread/turns/list is unavailable before first user message"
            else { throw EvidenceIssue.unavailable }
            return CodexHeaders(data: [], nextCursor: nil)
        }
    }

    /// No first-page shortcut. An identical quote can recur on the last page.
    func result(_ grant: CodexGrant) throws -> EvidenceResult {
        var entries = [CodexPage.Entry]()
        var cursors = Set<String>()
        var remaining = 131_072
        var params: [String: Any] = [
            "threadId": grant.binding.thread, "turnId": grant.turn, "limit": 4,
        ]
        for _ in 0..<8 {
            guard remaining > 0 else { throw EvidenceIssue.limit }
            let (page, count): (CodexPage, Int) = try response(
                "thread/items/list", params, budget: min(remaining, 65_536))
            remaining -= count
            try validate(page, for: grant, first: entries.isEmpty)
            entries.append(contentsOf: page.data)
            guard let cursor = page.nextCursor else {
                return try EvidenceResult(grant: grant, entries: entries)
            }
            guard (1...1024).contains(cursor.utf8.count), cursors.insert(cursor).inserted else {
                throw EvidenceIssue.mismatch
            }
            params["cursor"] = cursor
        }
        throw EvidenceIssue.limit
    }

    private func validate(_ page: CodexPage, for grant: CodexGrant, first: Bool) throws {
        // Stop before the next request if this page already rules out the candidate.
        guard (1...4).contains(page.data.count), page.data.allSatisfy({ $0.turnId == grant.turn }),
            !first || page.data.first?.item.matches(grant.approved) == true
        else { throw EvidenceIssue.mismatch }
    }
}

extension CodexEndpoint {
    /// A blocked socket only holds a dispatch worker up to its timeout.
    /// Cancellation prevents later requests, including subsequent pages.
    func read<Value: Sendable>(
        _ body: @escaping @Sendable (CodexRequest) throws -> Value
    ) async throws -> Value {
        let file = try await prepareSocket()
        let cancellation = CodexRequest.Cancellation()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    let result = Result {
                        guard !cancellation.stopped.withLock({ $0 }) else {
                            throw CancellationError()
                        }
                        try connect(file)
                        return try body(CodexRequest(file, cancellation: cancellation))
                    }
                    continuation.resume(with: result)
                }
            }
        } onCancel: {
            cancellation.stopped.withLock { $0 = true }
        }
    }
}
