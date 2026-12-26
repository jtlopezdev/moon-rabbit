// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Synchronization

/// Owned by the fresh pane after launch. Disconnect retires the pair's
/// access but leaves the independent TUI and its server running until exit.
@MainActor
final class CodexServer {
    let endpoint: CodexEndpoint
    let directory: String
    let reaped: TerminalChildReaped
    private let process: Process
    private var stopped = false

    init(_ installation: CodexInstallation, directory: String) throws {
        var buffer = Array("/private/tmp/mr-check.XXXXXXXX".utf8CString)
        guard let name = mkdtemp(&buffer) else { throw CodexIssue.unavailable }
        let temporary = URL(fileURLWithPath: String(cString: name), isDirectory: true)
        self.directory = directory
        let cleaned = Mutex(false)
        reaped = { cleaned.withLock { $0 } }
        process = installation.process(directory: directory, temporary: temporary)
        process.terminationHandler = { _ in
            try? FileManager.default.removeItem(at: temporary)
            cleaned.withLock { $0 = true }
        }
        do {
            try process.run()
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
        endpoint = CodexEndpoint(
            path: temporary.appendingPathComponent("server.sock").path,
            server: process.processIdentifier)
    }

    var running: Bool { !stopped && process.isRunning }

    func waitUntilReady() async throws {
        for _ in 0..<80 {
            try Task.checkCancellation()
            guard running else { throw CodexIssue.unavailable }
            if let ids = try? await endpoint.read({ try $0.loaded() }) {
                guard ids.isEmpty else { throw CodexIssue.changed }
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw CodexIssue.unavailable
    }

    func pinFreshThread() async throws -> CodexHistory {
        for _ in 0..<120 {
            try await Task.sleep(for: .milliseconds(100))
            guard running else { throw CodexIssue.unavailable }
            let thread = try await endpoint.read { request -> String? in
                let loaded = try request.loaded()
                guard let thread = loaded.first else { return nil }
                guard loaded.count == 1, try request.headers(thread).beforeReview() == nil
                else { throw CodexIssue.changed }
                return thread
            }
            if let thread {
                let binding = CodexBinding(generation: UUID(), thread: thread, directory: directory)
                return CodexHistory(endpoint: endpoint, binding: binding)
            }
        }
        throw CodexIssue.unavailable
    }

    func stop() {
        if running { process.terminate() }
        stopped = true
    }

    isolated deinit { stop() }
}
