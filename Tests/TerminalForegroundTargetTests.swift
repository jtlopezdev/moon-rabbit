// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKitTesting
import Foundation

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func unsafePasteApprovalDoesNotFollowANewForegroundJob() async throws {
        let (controller, window) = try AppFixture.clipboard(foregroundTargetShell).scoped()
            .firstWindow()
        let terminal = controller.terminal
        let shell = try await terminal.readyForegroundTarget()

        terminal.pasteText("stale-approval\n")
        let sheet = try #require(window.attachedSheet)
        try terminal.startNewForegroundTarget(shell: shell)
        window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
        try await terminal.verifyNewForegroundInput()
    }

    @Test
    func promisedFileDoesNotFollowANewForegroundJob() async throws {
        let app = AppFixture(foregroundTargetShell).scoped()
        let terminal = try #require(
            app.delegate.controllers.first?.terminal as? SystemAppearanceTerminalView)
        let shell = try await terminal.readyForegroundTarget()
        let promise = ScreenshotPromiseFixture()

        // File delivery is queued on the main actor while the shell changes jobs.
        try #require(terminal.receivePromisedFiles([promise]))
        let file = try #require(promise.file)
        try terminal.startNewForegroundTarget(shell: shell)
        try await terminal.verifyNewForegroundInput()
        #expect(terminal.process.running)
        try await waitFor("the discarded drop folder to be removed while the pane is open") {
            !FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path)
        }
    }

    private var foregroundTargetShell: ShellLaunchPlan {
        let script = #"""
            set -m
            /bin/stty -echo icanon icrnl || exit 1
            printf 'shell-target-ready\n'
            IFS= read -r command || exit 1
            /bin/sh -c 'printf "\rnew-target-ready\n"; IFS= read -r received || exit 1
                printf "\rforeground-received:<%s>\n" "$received"; IFS= read -r finish'
            exit $?
            """#
        return ShellLaunchPlan(
            executable: "/bin/bash", arguments: ["-c", script], argumentZero: "bash",
            directory: "/private/tmp")
    }

    @Test
    func foregroundJobChangeInvalidatesPreparedFileInsertion() async throws {
        let home = try temporaryHome()
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        let terminal = try #require(session.view as? SystemAppearanceTerminalView)
        let host = try AppKitHost(terminal).scoped()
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
        try await eventually(FileManager.default.fileExists(atPath: bytes.path))
        let reader = try #require(terminal.process.foregroundJob())
        try #require(reader.shellPID == shell.shellPID && reader.shellGroup == shell.shellGroup)
        try #require(reader.group != shell.group)
        return bytes
    }
}

extension LocalProcessTerminalView {
    fileprivate func readyForegroundTarget() async throws -> Int32 {
        try await expectOutput("shell-target-ready", in: terminalText())
        let shell = process.shellPid
        try #require(shell > 0 && process.foregroundJob()?.group == shell)
        return shell
    }

    fileprivate func startNewForegroundTarget(shell: Int32) throws {
        send(txt: "start\n")
        try whileHoldingMainActor("the next foreground job to take the terminal") {
            guard let target = process.foregroundJob(), target.group != shell else {
                return false
            }
            return terminalText().contains("new-target-ready")
        }
    }

    fileprivate func verifyNewForegroundInput() async throws {
        await drainTerminalCallbacks()
        // Only the shell's "start" line may have crossed the PTY. A later
        // good line must never hide a stale paste or delayed file insertion.
        try #require(process.sendCount == 1)
        try #require(!terminalText().contains("foreground-received:"))
        send(txt: "kept-input\n")
        try await expectOutput("foreground-received:<", in: terminalText())
        let expected = "start\nkept-input\n".utf8.count
        try await waitFor("the PTY write completions") { process.total >= expected }
        #expect(process.sendCount == 2)
        #expect(process.total == expected)
        #expect(terminalText().contains("foreground-received:<kept-input>"))
    }

    fileprivate func terminalText() -> String {
        visibleLines.joined(separator: "\n")
    }
}
