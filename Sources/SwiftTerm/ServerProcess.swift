// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Synchronization

import class SwiftTerm.LocalProcess
import protocol SwiftTerm.LocalProcessDelegate
import enum SwiftTerm.LocalProcessError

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
private final class ServerProcess: TerminalServerProcess, LocalProcessDelegate {
    private let cleanup: @Sendable () -> Void
    private let finished = Mutex(false)
    private lazy var child = LocalProcess(delegate: self)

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
        try child.startProcessChecked(
            executable: plan.executable, args: plan.arguments,
            environment: plan.environment.map { "\($0.key)=\($0.value)" },
            execName: plan.argumentZero, currentDirectory: plan.directory
        ).get()
    }

    func terminate() {
        _ = child.terminateWithEscalation()
    }

    nonisolated func getWindowSize() -> winsize {
        winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0)
    }

    nonisolated func dataReceived(slice: ArraySlice<UInt8>) {}

    nonisolated func processTerminated(_ source: LocalProcess, exitCode: Int32?) { finish() }

    nonisolated func processFailedToStart(_ source: LocalProcess, error: LocalProcessError) {
        finish()
    }

    private nonisolated func finish() {
        cleanup()
        finished.withLock { $0 = true }
    }

    deinit {
        // Synchronous launch failures have no callback or quit tracker.
        if !finished.withLock({ $0 }) { cleanup() }
    }
}
