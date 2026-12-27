// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Only the adapter owns the child and its PTY.
@MainActor
protocol TerminalServerProcess: AnyObject {
    var pid: pid_t { get }
    var isRunning: Bool { get }
    var reaped: TerminalChildReaped { get }
    func terminate()
}

/// Owned by the fresh pane after launch. Disconnect retires the pair's
/// access but leaves the independent TUI and its server running until exit.
@MainActor
final class CodexServer {
    let endpoint: CodexEndpoint
    let directory: String
    var reaped: TerminalChildReaped { process.reaped }
    private let process: any TerminalServerProcess
    private var stopped = false

    init(_ installation: CodexInstallation, directory: String) throws {
        var buffer = Array("/private/tmp/mr-check.XXXXXXXX".utf8CString)
        guard let name = mkdtemp(&buffer) else { throw EvidenceIssue.unavailable }
        let temporary = URL(fileURLWithPath: String(cString: name), isDirectory: true)
        self.directory = directory
        let plan = installation.server(directory: directory, temporary: temporary)
        process = try launchTerminalServer(plan) {
            try? FileManager.default.removeItem(at: temporary)
        }
        endpoint = CodexEndpoint(
            path: temporary.appendingPathComponent("server.sock").path, server: process.pid)
    }

    var running: Bool { !stopped && process.isRunning }

    func waitUntilReady() async throws {
        for _ in 0..<80 {
            try Task.checkCancellation()
            guard running else { throw EvidenceIssue.unavailable }
            if let ids = try? await endpoint.read({ try $0.loaded() }) {
                guard ids.isEmpty else { throw EvidenceIssue.changed }
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw EvidenceIssue.unavailable
    }

    func pinFreshThread() async throws -> CodexHistory {
        for _ in 0..<120 {
            try await Task.sleep(for: .milliseconds(100))
            guard running else { throw EvidenceIssue.unavailable }
            let thread = try await endpoint.read { request -> String? in
                let loaded = try request.loaded()
                guard let thread = loaded.first else { return nil }
                guard loaded.count == 1, try request.headers(thread).beforeReview() == nil
                else { throw EvidenceIssue.changed }
                return thread
            }
            if let thread {
                let binding = CodexBinding(generation: UUID(), thread: thread, directory: directory)
                return CodexHistory(endpoint: endpoint, binding: binding)
            }
        }
        throw EvidenceIssue.unavailable
    }

    func stop() {
        if running { process.terminate() }
        stopped = true
    }

    isolated deinit { stop() }
}
