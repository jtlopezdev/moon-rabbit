// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [
        (true, "/bin/bash", true), (true, "/bin/bash", false), (false, "/bin/zsh", false),
    ])
    func loginProgramReplacement(beforePrompt: Bool, program: String, returns: Bool) async throws {
        let home = try temporaryHome()
        let reader = #" -c 'printf "waiting-%s\n" reader; IFS= read -r line'"#
        let chain = #"""
             --noprofile --norc -c 'printf "early-%s\n" reader; read gate; exec /bin/zsh -f -c "printf later-%s reader; read gate"'
            """#
        let command = "exec " + program + (returns ? chain : reader)
        let profile = beforePrompt ? command : "PS1='shell-prompt> '"
        try profile.write(to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
        let (_, controller, _) = try stockZshApp(historyHome: home.path).openWindow()
        if !beforePrompt {
            try await expectOutput("shell-prompt>", in: agentSmokeTranscript(controller))
            try #require(!controller.requiresCloseConfirmation)
            controller.terminal.send(txt: command + "\n")
        }
        let marker = returns ? "early-reader" : "waiting-reader"
        try await expectOutput(marker, in: agentSmokeTranscript(controller))
        let job = try #require(controller.terminal.process.foregroundJob())
        try #require(job.isShell && controller.requiresCloseConfirmation)
        if returns {
            controller.terminal.send(txt: "next\n")
            try await expectOutput("later-reader", in: agentSmokeTranscript(controller))
        }
        await drainTerminalCallbacks()
        #expect(controller.terminal.process.foregroundJob() == job)
        #expect(controller.requiresCloseConfirmation)
    }

    @Test(arguments: [false, true])
    func idleLoginInterpreterDoesNotLookReplaced(throughSymlink: Bool) async throws {
        let home = try temporaryHome()
        let link = home.appending(path: "zsh")
        try FileManager.default.createSymbolicLink(
            at: link, withDestinationURL: URL(filePath: "/bin/zsh"))
        let shell = throughSymlink ? link.path : "/bin/sh"
        let startup = home.appending(path: throughSymlink ? ".zshrc" : ".profile")
        try "PS1='idle-prompt> '\n".write(to: startup, atomically: true, encoding: .utf8)
        let (_, controller) = try AppFixture(
            .login(shell: shell, homeDirectory: home.path), home: home
        ).openController()
        // Input echo can arrive before the login interpreter finishes its initial exec.
        try await expectOutput("idle-prompt>", in: agentSmokeTranscript(controller))
        #expect(!controller.requiresCloseConfirmation)
        controller.terminal.send(txt: #"printf "idle-%s\n" login"# + "\n")
        try await expectOutput("idle-login", in: agentSmokeTranscript(controller))
        try #require(controller.terminal.process.foregroundJob()?.isShell == true)
        #expect(!controller.requiresCloseConfirmation)
    }

    @Test(arguments: [false, true])
    func workingJobReturnsToIdlePrompt(suspend: Bool) async throws {
        let home = try temporaryHome()
        let (app, controller, window) = try stockZshApp(historyHome: home.path).openWindow()
        let job = try await startWorkingReader(in: controller)
        let terminal = controller.terminal
        if suspend {
            terminal.send(txt: "\u{1a}")
            try await eventually(terminal.process.foregroundJob()?.isShell, equals: true)
            let sends = terminal.process.sendCount
            try app.press(.close, in: window)
            let content = try #require(window.attachedSheet?.contentView)
            try #require(alertButton("Cancel", in: content)).performClick(nil)
            try await waitFor("dismissal") { window.attachedSheet == nil }
            await drainTerminalCallbacks()
            #expect(terminal.process.sendCount == sends && !job.hasExited)
            try await terminal.sendLine("fg", until: terminal.process.foregroundJob() == job)
        }
        try await finishAtIdlePrompt(in: controller, app: app)
    }

    private func startWorkingReader(in controller: TerminalWindowController) async throws
        -> TerminalForegroundJob
    {
        let terminal = controller.terminal
        _ = try await terminal.waitForStockZsh()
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
        try app.press(.close, in: window)
        #expect(window.attachedSheet == nil && controller.activePane.session.isClosed)
    }

    @Test(arguments: [false, true])
    func closeApprovalDoesNotTransferToANewJobInTheSamePane(split: Bool) async throws {
        let (app, controller, window) = try AppFixture(closeShell).openWindow()
        let terminal = split ? try app.splitRight(in: controller) : controller.terminal
        terminal.send(txt: "work\n")
        try await expectOutput("close-ready", in: agentSmokeTranscript(controller))
        let first = try #require(terminal.process.foregroundJob())
        try app.press(.close, in: window)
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
        let home = try temporaryHome()
        let (app, controller, window) = try stockZshApp(historyHome: home.path).openWindow()
        let job = try await launchChainedReader(in: controller, replaceShell: replaceShell)
        var replies: [Bool] = []
        try #require(app.delegate.requestTermination { replies.append($0) } == .terminateLater)
        let original = try #require(window.attachedSheet)
        controller.terminal.send(txt: "next\n")
        try await expectOutput("second-ready", in: agentSmokeTranscript(controller))
        try #require(controller.terminal.process.foregroundJob() == job)
        try await approveThenCancelReplacement(in: window, original: original, button: "Quit")
        #expect(replies == [false])
        #expect(controller.terminal.process.running)
    }

    private func launchChainedReader(in controller: TerminalWindowController, replaceShell: Bool)
        async throws -> TerminalForegroundJob
    {
        let terminal = controller.terminal
        _ = try await terminal.waitForStockZsh()
        let command = #"""
            /bin/zsh -f -c 'printf "first-%s\n" ready; read gate; exec /bin/zsh -f -c "printf second-%s ready; read gate"'
            """#
        terminal.send(txt: (replaceShell ? "exec " : "") + command + "\n")
        try await expectOutput("first-ready", in: agentSmokeTranscript(controller))
        let job = try #require(terminal.process.foregroundJob())
        try #require(job.isShell == replaceShell)
        return job
    }

    private func approveThenCancelReplacement(
        in window: NSWindow, original: NSWindow, button: String
    ) async throws {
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
