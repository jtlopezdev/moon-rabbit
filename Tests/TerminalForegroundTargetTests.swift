import Foundation
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func unsafePasteApprovalDoesNotFollowANewForegroundJob() async throws {
        let app = AppFixture(foregroundTargetShell) { frame in
            SwiftTermSession(frame: frame, isClipboardTarget: { _ in true })
        }
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = controller.terminal
        let shell = try await readyForegroundTarget(in: terminal)

        terminal.pasteText("stale-approval\n")
        let sheet = try #require(window.attachedSheet)
        try startNewForegroundTarget(in: terminal, shell: shell)
        window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
        try await verifyNewForegroundInput(in: terminal)
    }

    @Test
    func promisedFileDoesNotFollowANewForegroundJob() async throws {
        let app = AppFixture(foregroundTargetShell)
        defer { app.close() }
        let terminal = try #require(
            app.delegate.controllers.first?.terminal as? SystemAppearanceTerminalView)
        let shell = try await readyForegroundTarget(in: terminal)
        let promise = ScreenshotPromiseFixture()

        // File delivery is queued on the main actor while the shell changes jobs.
        try #require(terminal.receivePromisedFiles([promise]))
        let file = try #require(promise.file)
        try startNewForegroundTarget(in: terminal, shell: shell)
        try await verifyNewForegroundInput(in: terminal)
        #expect(terminal.process.running)
        try await waitFor("the discarded drop folder to be removed while the pane is open") {
            !FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path)
        }
    }

    private func readyForegroundTarget(in terminal: LocalProcessTerminalView) async throws -> Int32
    {
        try await waitFor("the shell to own the terminal") {
            terminalText(terminal).contains("shell-target-ready")
        }
        let shell = terminal.process.shellPid
        try #require(shell > 0 && terminal.process.foregroundJob()?.group == shell)
        return shell
    }

    private func startNewForegroundTarget(in terminal: LocalProcessTerminalView, shell: Int32)
        throws
    {
        terminal.send(txt: "start\n")
        try whileHoldingMainActor("the next foreground job to take the terminal") {
            guard let target = terminal.process.foregroundJob(), target.group != shell else {
                return false
            }
            return terminalText(terminal).contains("new-target-ready")
        }
    }

    private func verifyNewForegroundInput(in terminal: LocalProcessTerminalView) async throws {
        await drainTerminalCallbacks()
        // Only the shell's "start" line may have crossed the PTY. A later
        // good line must never hide a stale paste or delayed file insertion.
        try #require(terminal.process.sendCount == 1)
        try #require(!terminalText(terminal).contains("foreground-received:"))
        terminal.send(txt: "kept-input\n")
        try await waitFor("the new foreground job to report the input it received") {
            terminalText(terminal).contains("foreground-received:<")
        }
        let expected = "start\nkept-input\n".utf8.count
        try await waitFor("the PTY write completions") { terminal.process.total >= expected }
        #expect(terminal.process.sendCount == 2)
        #expect(terminal.process.total == expected)
        #expect(terminalText(terminal).contains("foreground-received:<kept-input>"))
    }

    private func terminalText(_ terminal: LocalProcessTerminalView) -> String {
        terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).joined(separator: "\n")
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
}
