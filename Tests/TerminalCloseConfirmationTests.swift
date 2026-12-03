import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func closingAForegroundJobRequiresApprovalAndLeavesTheOtherTabRunning() async throws {
        let presenter = ClosePresenterFixture()
        let app = AppFixture(closeShell, closeConfirmation: presenter.confirmation)
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let firstWindow = try #require(first.window)
        app.delegate.newWindowForTab(nil)
        let job = try #require(app.delegate.controllers.last)
        let jobWindow = try #require(job.window)
        try await startForegroundJob(in: job)

        jobWindow.performClose(nil)
        jobWindow.performClose(nil)
        #expect(presenter.prompts == [.close])
        #expect(app.delegate.requestTermination { _ in } == .terminateCancel)
        try presenter.takeReply()(false)
        #expect(job.terminal.process.running)
        #expect(app.delegate.controllers.count == 2)

        jobWindow.performClose(nil)
        try presenter.takeReply()(true)
        try await waitFor("approved tab close") { !job.terminal.process.running }
        #expect(app.delegate.controllers.count == 1)
        #expect(firstWindow.isVisible && first.terminal.process.running)
    }

    @Test
    func quitAsksOnceForAllRunningJobsAndRepliesOncePerDecision() async throws {
        let presenter = ClosePresenterFixture()
        let app = AppFixture(closeShell, closeConfirmation: presenter.confirmation)
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        try await waitFor("idle shell foreground") { !first.requiresCloseConfirmation }
        #expect(app.delegate.requestTermination { _ in } == .terminateNow)
        try await startForegroundJob(in: first)
        app.delegate.newWindow(nil)
        let second = try #require(app.delegate.controllers.last)
        try await startForegroundJob(in: second)
        try await requireQuitDecisions(in: app, presenter: presenter)
    }

    @Test
    func blockedProgramInShellShowsARealSheetAndCanBeCancelled() async throws {
        let app = AppFixture(closeShell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        controller.terminal.send(txt: "block\n")
        try await waitFor("blocked program report") { controller.needsInput }
        window.performClose(nil)
        let sheet = try #require(window.attachedSheet)
        window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
        try await waitFor("dismissed confirmation") { window.attachedSheet == nil }
        #expect(window.isVisible)
        #expect(controller.terminal.process.running)
    }

    @Test
    func quitShowsARealSheetAndCanBeCancelled() async throws {
        let app = AppFixture(closeShell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try await startForegroundJob(in: controller)
        var reply: Bool?

        #expect(app.delegate.requestTermination { reply = $0 } == .terminateLater)
        let sheet = try #require(window.attachedSheet)
        window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
        try await waitFor("dismissed quit confirmation") { reply != nil }
        #expect(reply == false)
        #expect(controller.terminal.process.running)
    }

    @Test
    func quitPreservesTheSessionWhenThereIsNoVisibleSheetWindow() async throws {
        let app = AppFixture(closeShell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try await startForegroundJob(in: controller)
        window.orderOut(nil)
        #expect(app.delegate.requestTermination { _ in } == .terminateCancel)
        #expect(controller.terminal.process.running)
    }

    @Test
    func processGroupProbeWithoutAnOpenPtyReturnsNoGroup() {
        let controller = TerminalWindowController()
        defer { controller.window?.close() }
        #expect(controller.terminal.process.foregroundProcessGroup() == nil)
        #expect(!controller.requiresCloseConfirmation)
    }

    @Test
    func closeShortcutConfirmsAndClosesOnlyTheProtectedPane() async throws {
        let presenter = ClosePresenterFixture()
        let app = AppFixture(closeShell, closeConfirmation: presenter.confirmation)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let original = controller.terminal
        let split = try app.splitRight(in: controller)
        try await startForegroundJob(in: controller)
        try app.press("w", keyCode: 13, in: window)
        try app.press("w", keyCode: 13, in: window)
        #expect(presenter.prompts == [.closePane])
        let staleReply = try presenter.takeReply()
        staleReply(false)
        #expect(original.process.running && split.process.running)
        try app.press("w", keyCode: 13, in: window)
        staleReply(true)
        #expect(split.process.running)
        try presenter.takeReply()(true)
        try await waitFor("only the approved pane to close") { !split.process.running }
        #expect(window.isVisible && original.process.running)
        #expect(controller.terminal === original)
    }

    @Test
    func closeShortcutLeavesAProtectedBackgroundPaneRunning() async throws {
        let presenter = ClosePresenterFixture()
        let app = AppFixture(closeShell, closeConfirmation: presenter.confirmation)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let original = controller.terminal
        try await waitFor("idle original shell") { !controller.requiresCloseConfirmation }
        let split = try app.splitRight(in: controller)
        try await startForegroundJob(in: controller)
        try #require(window.makeFirstResponder(original))

        try app.press("w", keyCode: 13, in: window)
        #expect(presenter.prompts.isEmpty)
        try await waitFor("idle pane closed") { !original.process.running }
        #expect(window.isVisible && split.process.running)
        #expect(controller.terminal === split)
    }

    @Test
    func quitAndWindowCloseProtectBothForegroundPanes() async throws {
        let presenter = ClosePresenterFixture()
        let app = AppFixture(closeShell, closeConfirmation: presenter.confirmation)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let original = controller.terminal
        try await startForegroundJob(in: controller)
        let split = try app.splitRight(in: controller)
        try await startForegroundJob(in: controller)

        #expect(app.delegate.requestTermination { _ in } == .terminateLater)
        #expect(presenter.prompts == [.quit(2)])
        try presenter.takeReply()(false)
        window.performClose(nil)
        #expect(presenter.prompts == [.quit(2), .closeTab])
        #expect(window.isVisible && original.process.running && split.process.running)
        try presenter.takeReply()(true)
        try await waitFor("both panes to close") {
            !original.process.running && !split.process.running
        }
        #expect(app.delegate.controllers.isEmpty)
    }

    private func requireQuitDecisions(in app: AppFixture, presenter: ClosePresenterFixture)
        async throws
    {
        var replies: [Bool] = []
        #expect(app.delegate.requestTermination { replies.append($0) } == .terminateLater)
        #expect(app.delegate.requestTermination { replies.append($0) } == .terminateLater)
        #expect(presenter.prompts == [.quit(2)])
        let staleReply = try presenter.takeReply()
        staleReply(false)
        #expect(replies == [false])
        #expect(app.delegate.controllers.allSatisfy { $0.terminal.process.running })

        #expect(app.delegate.requestTermination { replies.append($0) } == .terminateLater)
        staleReply(true)
        #expect(replies == [false])
        try presenter.takeReply()(true)
        #expect(replies == [false, true])
        let sessions = app.delegate.controllers
        app.delegate.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification, object: app.application))
        try await waitFor("approved quit") { sessions.allSatisfy { !$0.terminal.process.running } }
    }

    private var closeShell: ShellLaunchPlan {
        let script = #"""
            set -m
            printf 'shell-ready\n'
            while IFS= read -r action; do
                case "$action" in
                    work) /bin/sh -c 'printf "close-ready\n"; IFS= read -r line' ;;
                    block) printf '\033]7501;app=fixture-deploy:state=blocked\007' ;;
                esac
            done
            """#
        return ShellLaunchPlan(
            executable: "/bin/bash", arguments: ["--noprofile", "--norc", "-m", "-c", script],
            argumentZero: "bash",
            directory: "/private/tmp")
    }

    private func startForegroundJob(in controller: TerminalWindowController) async throws {
        controller.terminal.send(txt: "work\n")
        try await waitFor("foreground child barrier") {
            String(decoding: controller.terminal.getBufferAsData(), as: UTF8.self)
                .contains("close-ready")
        }
        #expect(controller.requiresCloseConfirmation)
    }
}

@MainActor
private final class ClosePresenterFixture {
    private(set) var prompts: [TerminalClosePrompt] = []
    private var reply: TerminalCloseConfirmation.Reply?

    lazy var confirmation = TerminalCloseConfirmation { [weak self] prompt, _, reply in
        self?.prompts.append(prompt)
        self?.reply = reply
    }

    func takeReply() throws -> TerminalCloseConfirmation.Reply {
        let pending = try #require(reply)
        reply = nil
        return pending
    }
}
