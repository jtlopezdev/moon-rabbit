// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func foregroundJobChangeInvalidatesPreparedFileInsertion() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        let terminal = try #require(session.view as? SystemAppearanceTerminalView)
        let host = try AppKitHost(terminal)
        defer { host.close() }
        defer { _ = session.close() }
        try host.byRole(.textArea).exactlyOne().focus()
        session.launch(handoffShell(in: home))
        try await waitFor("the initial shell") {
            FileManager.default.fileExists(atPath: home.appending(path: "ready").path)
        }
        let shell = try #require(terminal.process.foregroundJob())
        try #require(shell.isShell)
        let sends = terminal.process.sendCount
        let original = try #require(session.prepareFileInsertion())
        let bytes = try await startReader(in: home, replacing: shell, terminal: terminal)
        try #require(terminal.process.sendCount == sends)
        original("'/tmp/old'")
        try #require(terminal.process.sendCount == sends)
        let fresh = try #require(session.prepareFileInsertion())
        fresh("'/tmp/new'")
        try host.typePrintableASCII("x")
        try await verifyPastedBytes(Data("'/tmp/new'x".utf8), at: bytes)
        try host.checkIsolation()
    }

    private func handoffShell(in home: URL) -> ShellLaunchPlan {
        let reader = rawInputReader(in: home)
        // Keep the shell alive while a different job reads from the same terminal.
        let script = #"""
            set +m
            : >ready || exit 1
            while [ ! -f advance ]; do /bin/sleep 0.02; done
            set -m || exit 2
            "$@"
            exit $?
            """#
        return ShellLaunchPlan(
            executable: "/bin/bash",
            arguments: ["-c", script, "bash", reader.executable] + reader.arguments,
            argumentZero: "bash", directory: home.path)
    }

    private func startReader(
        in home: URL, replacing shell: TerminalForegroundJob, terminal: SystemAppearanceTerminalView
    ) async throws -> URL {
        // Typing a command would itself cancel the older insertion.
        try Data().write(to: home.appending(path: "advance"))
        let bytes = home.appending(path: "bytes")
        try await waitFor("the new foreground reader") {
            FileManager.default.fileExists(atPath: bytes.path)
        }
        let reader = try #require(terminal.process.foregroundJob())
        try #require(reader.shellPID == shell.shellPID && reader.shellGroup == shell.shellGroup)
        try #require(reader.group != shell.group)
        return bytes
    }
}
