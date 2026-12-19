// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func startupProgramReturningToTheLoginImageStillNeedsConsent() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let profile = #"""
            exec /bin/bash --noprofile --norc -c 'printf "early-%s\n" reader; read gate; exec /bin/zsh -f -c "printf later-%s reader; read gate"'
            """#
        try profile.write(to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
        let app = stockZshApp(historyHome: home.path)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        try await waitFor("the startup replacement") {
            agentSmokeTranscript(controller).contains("early-reader")
        }
        let job = try #require(controller.terminal.process.foregroundJob())
        try #require(job.isShell && controller.requiresCloseConfirmation)
        controller.terminal.send(txt: "next\n")
        try await waitFor("a new reader in the original executable") {
            agentSmokeTranscript(controller).contains("later-reader")
        }
        await drainTerminalCallbacks()
        #expect(controller.terminal.process.foregroundJob() == job)
        #expect(controller.requiresCloseConfirmation)
    }

    @Test(arguments: [false, true])
    func idleLoginInterpreterDoesNotLookReplaced(throughSymlink: Bool) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let link = home.appending(path: "zsh")
        try FileManager.default.createSymbolicLink(
            at: link, withDestinationURL: URL(filePath: "/bin/zsh"))
        let shell = throughSymlink ? link.path : "/bin/sh"
        let startup = home.appending(path: throughSymlink ? ".zshrc" : ".profile")
        try "PS1='idle-prompt> '\n".write(to: startup, atomically: true, encoding: .utf8)
        let app = AppFixture(.login(shell: shell, homeDirectory: home.path)) {
            SwiftTermSession(frame: $0, parentEnvironment: ["HOME": home.path])
        }
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        // Input echo can arrive before the login interpreter finishes its initial exec.
        try await waitFor("the login shell's first prompt") {
            agentSmokeTranscript(controller).contains("idle-prompt>")
        }
        #expect(!controller.requiresCloseConfirmation)
        controller.terminal.send(txt: #"printf "idle-%s\n" login"# + "\n")
        try await waitFor("the login shell to accept input") {
            agentSmokeTranscript(controller).contains("idle-login")
        }
        try #require(controller.terminal.process.foregroundJob()?.isShell == true)
        #expect(!controller.requiresCloseConfirmation)
    }

    @Test
    func aStoppedJobSurvivesCancellationAndExitsBackToAnIdleShell() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let app = stockZshApp(historyHome: home.path)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let terminal = controller.terminal
        let window = try #require(controller.window)
        let job = try await startWorkingReader(in: controller)
        terminal.send(txt: "\u{1a}")
        try await waitFor("the shell to reclaim its terminal") {
            terminal.process.foregroundJob()?.isShell == true
        }
        let sends = terminal.process.sendCount
        try app.press("w", keyCode: 13, in: window)
        let content = try #require(window.attachedSheet?.contentView)
        try #require(alertButton("Cancel", in: content)).performClick(nil)
        try await waitFor("dismissal") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
        #expect(terminal.process.sendCount == sends && !job.hasExited)
        terminal.send(txt: "fg\n")
        try await waitFor("the suspended job to resume") { terminal.process.foregroundJob() == job }
        try await finishAtIdlePrompt(in: controller, app: app)
    }

    @Test
    func aWorkingReportAloneDoesNotBlockAnIdlePrompt() async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let app = stockZshApp(historyHome: home.path)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        _ = try await startWorkingReader(in: controller)
        try await finishAtIdlePrompt(in: controller, app: app)
    }

    private func startWorkingReader(in controller: TerminalWindowController) async throws
        -> TerminalForegroundJob
    {
        let terminal = controller.terminal
        _ = try await waitForStockZsh(terminal)
        let command = #"""
            /bin/sh -c 'printf "\033]7501;state=working:app=codex\007"; printf "ready-%s\n" job; IFS= read -r line; printf "done:%s\n" "$line"'
            """#
        terminal.send(txt: command + "\n")
        try await waitFor("the working child") {
            agentSmokeTranscript(controller).contains("ready-job")
                && terminal.sessionStatuses.first?.state == .working
        }
        let job = try #require(terminal.process.foregroundJob())
        try #require(!job.isShell && controller.requiresCloseConfirmation)
        return job
    }

    private func finishAtIdlePrompt(in controller: TerminalWindowController, app: AppFixture)
        async throws
    {
        let terminal = controller.terminal
        terminal.send(txt: "finish\n")
        try await waitFor("the job to consume the intended input and exit") {
            agentSmokeTranscript(controller).contains("done:finish")
                && terminal.process.foregroundJob()?.isShell == true
        }
        await drainTerminalCallbacks()
        try #require(terminal.sessionStatuses.first?.state == .working)
        #expect(!controller.requiresCloseConfirmation)
        let window = try #require(controller.window)
        try app.press("w", keyCode: 13, in: window)
        #expect(window.attachedSheet == nil && controller.activePane.session.isClosed)
    }

    @Test(arguments: [true, false])
    func shellReplacementBeforeTheFirstPromptOrWithTheSameExecutable(beforePrompt: Bool)
        async throws
    {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let replacement = beforePrompt ? "/bin/bash" : "/bin/zsh"
        let command =
            "exec " + replacement + #" -c 'printf "waiting-%s\n" reader; IFS= read -r line'"#
        let profile = beforePrompt ? command : "PS1='shell-prompt> '"
        try profile.write(to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
        let app = stockZshApp(historyHome: home.path)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        if !beforePrompt {
            try await waitFor("first prompt") {
                agentSmokeTranscript(controller).contains("shell-prompt>")
            }
            try #require(!controller.requiresCloseConfirmation)
            controller.terminal.send(txt: command + "\n")
        }
        try await waitFor("the replacement reader") {
            agentSmokeTranscript(controller).contains("waiting-reader")
        }
        try #require(controller.terminal.process.foregroundJob()?.isShell == true)
        #expect(controller.requiresCloseConfirmation)
        await drainTerminalCallbacks()
        #expect(controller.requiresCloseConfirmation)
    }

    @Test(arguments: [false, true])
    func closeApprovalDoesNotTransferToANewJobInTheSamePane(split: Bool) async throws {
        let app = AppFixture(closeShell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = split ? try app.splitRight(in: controller) : controller.terminal
        terminal.send(txt: "work\n")
        try await waitFor("the first job") {
            agentSmokeTranscript(controller).contains("close-ready")
        }
        let first = try #require(terminal.process.foregroundJob())
        try app.press("w", keyCode: 13, in: window)
        let original = try #require(window.attachedSheet)
        terminal.send(txt: "finish\nwork\n")
        try await waitFor("a different job") {
            guard let job = terminal.process.foregroundJob() else { return false }
            return !job.isShell && job != first
        }
        try await approveThenCancelReplacement(in: window, original: original, button: "Close")
        #expect(terminal.process.running && !controller.activePane.session.isClosed)
    }

    @Test(arguments: [false, true])
    func quitRechecksExecEvenWithUnchangedGroups(replaceShell: Bool) async throws {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let app = stockZshApp(historyHome: home.path)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let job = try await launchChainedReader(in: controller, replaceShell: replaceShell)
        var replies: [Bool] = []
        try #require(app.delegate.requestTermination { replies.append($0) } == .terminateLater)
        let original = try #require(window.attachedSheet)
        controller.terminal.send(txt: "next\n")
        try await waitFor("the second executable") {
            agentSmokeTranscript(controller).contains("second-ready")
        }
        try #require(controller.terminal.process.foregroundJob() == job)
        try await approveThenCancelReplacement(in: window, original: original, button: "Quit")
        #expect(replies == [false])
        #expect(controller.terminal.process.running)
    }

    private func launchChainedReader(in controller: TerminalWindowController, replaceShell: Bool)
        async throws -> TerminalForegroundJob
    {
        let terminal = controller.terminal
        _ = try await waitForStockZsh(terminal)
        let command = #"""
            /bin/zsh -f -c 'printf "first-%s\n" ready; read gate; exec /bin/zsh -f -c "printf second-%s ready; read gate"'
            """#
        terminal.send(txt: (replaceShell ? "exec " : "") + command + "\n")
        try await waitFor("the first executable") {
            agentSmokeTranscript(controller).contains("first-ready")
        }
        let job = try #require(terminal.process.foregroundJob())
        try #require(job.isShell == replaceShell)
        return job
    }

    private func approveThenCancelReplacement(
        in window: NSWindow, original: NSWindow, button: String
    )
        async throws
    {
        let content = try #require(original.contentView)
        let controller = try #require(window.windowController as? TerminalWindowController)
        let session = controller.activePane.session
        try #require(alertButton(button, in: content)).performClick(nil)
        try await waitFor("a new sheet or an unintended close") {
            window.attachedSheet.map { $0 !== original } == true || session.isClosed
        }
        try #require(!session.isClosed)
        await drainTerminalCallbacks()
        let replacement = try #require(window.attachedSheet?.contentView)
        try #require(alertButton("Cancel", in: replacement)).performClick(nil)
        try await waitFor("the replacement confirmation to close") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
    }
}
