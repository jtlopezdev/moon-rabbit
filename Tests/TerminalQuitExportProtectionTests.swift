import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

enum ExportQuitDecision: CaseIterable {
    case unchanged, cancelReplacement, approveReplacement
}

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func quitConfirmsAJobThatStartsWhileScrollbackIsExporting(approve: Bool) async throws {
        let directory = try makeExportDirectory()
        let app = AppFixture(closeShell)
        defer {
            app.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let controller = try #require(app.delegate.controllers.first)
        let destination = directory.appending(path: "transcript.txt")
        var replies: [Bool] = []
        try await deferQuitForExport(in: app, from: controller, to: destination) {
            replies.append($0)
        }
        let window = try #require(controller.window)
        runAppTerminationLoop { window.attachedSheet != nil || !replies.isEmpty }

        let content = try #require(window.attachedSheet?.contentView)
        #expect(textValues(in: content).contains("Quit Moon Rabbit?"))
        #expect(FileManager.default.fileExists(atPath: destination.path))
        let session = controller.activePane.session
        #expect(replies.isEmpty && !session.isClosed)
        try #require(alertButton(approve ? "Quit" : "Cancel", in: content)).performClick(nil)
        runAppTerminationLoop { !replies.isEmpty }
        #expect(replies == [approve])
        #expect(session.isClosed == approve)
    }

    @Test
    func quitReconfirmsWhenADifferentPaneBecomesProtected() async throws {
        let presenter = ClosePresenterFixture()
        let app = AppFixture(closeShell, closeConfirmation: presenter.confirmation)
        defer { app.close() }
        let original = try #require(app.delegate.controllers.first)
        try app.press("n", keyCode: 45, in: try #require(original.window))
        let replacement = try #require(app.delegate.controllers.last)
        try await waitFor("both shells to own their terminals") {
            [original, replacement].allSatisfy {
                $0.activePane.session.foregroundActivity() == .shell
            }
        }
        try await startJob(in: original)
        var replies: [Bool] = []
        try #require(app.delegate.requestTermination { replies.append($0) } == .terminateLater)
        #expect(presenter.prompts == [.quit(1)])

        original.terminal.send(txt: "finish\n")
        try await waitFor("the original shell to retake the terminal") {
            original.activePane.session.foregroundActivity() == .shell
        }
        try await startJob(in: replacement)
        try presenter.takeReply()(true)
        #expect(presenter.prompts == [.quit(1), .quit(1)])
        #expect(replies.isEmpty && !replacement.activePane.session.isClosed)
        try presenter.takeReply()(false)
        #expect(replies == [false])
    }

    private func deferQuitForExport(
        in app: AppFixture, from controller: TerminalWindowController, to destination: URL,
        reply: @escaping TerminalCloseConfirmation.Reply
    ) async throws {
        let session = controller.activePane.session
        try await waitFor("the shell to own the terminal") {
            session.foregroundActivity() == .shell
                && controller.terminal.visibleRowsText(0..<8).contains("shell-ready")
        }
        try chooseExportDestination(on: controller.terminal, in: app).select(destination)
        try #require(app.delegate.requestTermination(reply: reply) == .terminateLater)
        #expect(controller.window?.attachedSheet == nil)

        // The accepted export completes on the main run loop. Keep it queued
        // until the child owns the PTY and has completed its initial exec.
        controller.terminal.send(txt: "work\n")
        try whileHoldingMainActor("a new job to take the terminal") {
            session.foregroundActivity() == .job
                && agentSmokeTranscript(controller).contains("close-ready")
        }
    }

    private func startJob(in controller: TerminalWindowController) async throws {
        controller.terminal.send(txt: "work\n")
        try await waitFor("the job to take the terminal") {
            controller.activePane.session.foregroundActivity() == .job
                && agentSmokeTranscript(controller).contains("close-ready")
        }
    }
}

extension TerminalWindowTests {
    @Test(arguments: ExportQuitDecision.allCases)
    func quitApprovalDuringExportAppliesOnlyToTheApprovedJob(_ decision: ExportQuitDecision)
        async throws
    {
        let directory = try makeExportDirectory()
        let quit = ExportQuitProbe()
        let app = AppFixture(closeShell, closeConfirmation: quit.presenter.confirmation)
        defer {
            app.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let controller = try #require(app.delegate.controllers.first)
        try await startJob(in: controller)
        let terminal = controller.terminal
        let destination = directory.appending(path: "transcript.txt")
        try chooseExportDestination(on: terminal, in: app).select(destination)
        let original = try quit.approve(in: app)
        if decision != .unchanged { try replaceExportJob(in: terminal) }
        let job = try #require(terminal.process.foregroundJob())
        let sends = terminal.process.sendCount
        try await quit.finish(decision, after: original, in: controller.activePane.session)
        #expect(try String(contentsOf: destination, encoding: .utf8).contains("close-ready"))
        #expect(terminal.process.sendCount == sends)
        if decision == .cancelReplacement { try await verifyCancelledJob(job, in: terminal) }
    }

    private func replaceExportJob(in terminal: LocalProcessTerminalView) throws {
        // The export may be on disk, but its completion stays queued until both handoffs finish.
        let first = try #require(terminal.process.foregroundJob())
        try #require(!first.isShell)
        terminal.send(txt: "finish\n")
        try whileHoldingMainActor("the original shell to retake the terminal") {
            terminal.process.foregroundJob()?.isShell == true
        }
        terminal.send(txt: "work\n")
        try whileHoldingMainActor("a second job in the same pane") {
            guard let job = terminal.process.foregroundJob(), !job.isShell, job != first else {
                return false
            }
            // A group can become foreground before its child has finished exec.
            let rows = terminal.visibleRowsText(0..<terminal.terminalDimensions.rows)
            return rows.filter { $0.contains("close-ready") }.count == 2
        }
    }

    private func verifyCancelledJob(
        _ job: TerminalForegroundJob, in terminal: LocalProcessTerminalView
    ) async throws {
        try #require(terminal.process.foregroundJob() == job)
        terminal.send(txt: "finish\n")
        try await waitFor("the replacement job to consume input and exit") {
            terminal.process.foregroundJob()?.isShell == true
        }
    }
}

@MainActor
private final class ExportQuitProbe {
    let presenter = ClosePresenterFixture()
    private var replies: [Bool] = []

    func approve(in app: AppFixture) throws -> TerminalCloseConfirmation.Reply {
        let decision = app.delegate.requestTermination { [weak self] in self?.replies.append($0) }
        try #require(decision == .terminateLater)
        try #require(presenter.prompts == [.quit(1)])
        let approve = try presenter.takeReply()
        approve(true)
        try #require(app.delegate.scrollbackExports.isDeferringQuit && replies.isEmpty)
        return approve
    }

    func finish(
        _ decision: ExportQuitDecision, after original: TerminalCloseConfirmation.Reply,
        in session: any TerminalSession
    ) async throws {
        runAppTerminationLoop { !replies.isEmpty || presenter.prompts.count > 1 }
        let approved = decision != .cancelReplacement
        if decision != .unchanged {
            try #require(presenter.prompts == [.quit(1), .quit(1)])
            original(true)
            try #require(replies.isEmpty && !session.isClosed)
            let reply = try presenter.takeReply()
            reply(approved)
            reply(!approved)
        }
        runAppTerminationLoop { !replies.isEmpty }
        await drainTerminalCallbacks()
        #expect(presenter.prompts.count == (decision == .unchanged ? 1 : 2))
        #expect(replies == [approved])
        #expect(session.isClosed == approved)
    }
}
