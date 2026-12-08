import AppKit
import Testing

@testable import MoonRabbit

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
        // until the real PTY has transferred the foreground to the job.
        controller.terminal.send(txt: "work\n")
        try whileHoldingMainActor("a new job to take the terminal") {
            session.foregroundActivity() == .job
        }
    }

    private func startJob(in controller: TerminalWindowController) async throws {
        controller.terminal.send(txt: "work\n")
        try await waitFor("the job to take the terminal") {
            controller.activePane.session.foregroundActivity() == .job
        }
    }
}
