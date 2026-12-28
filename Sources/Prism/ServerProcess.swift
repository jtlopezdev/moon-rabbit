// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Synchronization

/// Unix-listening Codex does not exit on stdin EOF. Give the server its own
/// controlling PTY so the kernel sends a hangup even on abrupt app exit.
/// No input is sent here. Only the pinned socket carries requests and results.
@MainActor
func launchTerminalServer(
    _ plan: ShellLaunchPlan, cleanup: @escaping @Sendable () -> Void
) throws -> any TerminalServerProcess {
    let process = ServerProcess(cleanup: cleanup)
    try process.start(plan)
    return process
}

@MainActor
private final class ServerProcess: TerminalServerProcess {
    private let cleanup: @Sendable () -> Void
    private let finished = Mutex(false)
    private let child = TerminalProcess()

    init(cleanup: @escaping @Sendable () -> Void) {
        self.cleanup = cleanup
    }

    // The application's existing quit tracker keeps the delegate alive
    // through reaping without retaining the pane, server or review.
    var reaped: TerminalChildReaped { { [self] in finished.withLock { $0 } } }
    var pid: pid_t { child.shellPid }
    var isRunning: Bool { child.running && pid > 0 }

    func start(_ plan: ShellLaunchPlan) throws {
        guard FileManager.default.isExecutableFile(atPath: plan.executable)
        else { throw CocoaError(.executableNotLoadable) }
        let environment = plan.environment.map { "\($0.key)=\($0.value)" }.sorted()
        let size = winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0)
        guard
            child.start(
                plan, environment: environment, size: size,
                receive: { _ in }, finish: { [self] _ in finish() })
        else { throw CocoaError(.executableNotLoadable) }
    }

    func terminate() {
        _ = child.terminate()
    }

    private nonisolated func finish() {
        cleanup()
        finished.withLock { $0 = true }
    }

    deinit {
        // Validation can fail before the process installs its completion handler.
        if !finished.withLock({ $0 }) { cleanup() }
    }
}
