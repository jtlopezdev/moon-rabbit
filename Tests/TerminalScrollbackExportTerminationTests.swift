import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func exportsToTheSameDestinationKeepTheLastAcceptedSnapshot() async throws {
        let directory = try makeExportDirectory()
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer {
            app.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let window = try #require(app.delegate.controllers.first?.window)
        let exports = TerminalScrollbackExports()
        let destination = directory.appending(path: "transcript.txt")
        let choose: ScrollbackDestinationChooser = { _, reply in reply(destination) }
        let newer = Data("latest transcript".utf8)
        exports.present(Data(repeating: 120, count: 16_000_000), in: window, choose: choose)
        exports.present(newer, in: window, choose: choose)
        var succeeded: Bool?
        #expect(exports.deferQuitIfWriting { succeeded = $0 })
        try await waitFor("both writes to the same file") { succeeded != nil }
        #expect(succeeded == true)
        #expect(try Data(contentsOf: destination) == newer)
    }

    @Test
    func quitWaitsForAcceptedExportsAfterTheLastWindowCloses() async throws {
        let directory = try makeExportDirectory()
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer {
            app.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let destinations = ["first.txt", "second.txt"].map { directory.appending(path: $0) }
        for destination in destinations {
            try chooseExportDestination(on: controller.terminal, in: app).select(destination)
        }
        window.close()
        #expect(app.delegate.controllers.isEmpty)
        try await expectQuitAfterExports(to: destinations, in: app)
    }

    @Test(arguments: [false, true])
    func aFailedExportCancelsQuit(protectedSession: Bool) async throws {
        let directory = try makeExportDirectory()
        let presenter = ClosePresenterFixture()
        let app = AppFixture(ProgramBadgeFixture.shell, closeConfirmation: presenter.confirmation)
        defer {
            app.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let controller = try #require(app.delegate.controllers.first)
        try await prepareQuitSession(controller, protected: protectedSession)
        let chooser = try chooseExportDestination(on: controller.terminal, in: app)
        let window = try #require(controller.window)
        try chooser.select(directory.appending(path: "missing/transcript.txt"))
        var replies: [Bool] = []
        #expect(app.delegate.requestTermination { replies.append($0) } == .terminateLater)
        #expect(presenter.prompts == (protectedSession ? [.quit(1)] : []))

        try await expectExportErrorSheet(in: window)
        if protectedSession { try presenter.takeReply()(true) }
        #expect(replies == [false])
        #expect(controller.terminal.process.running)
    }

    private func prepareQuitSession(_ controller: TerminalWindowController, protected: Bool)
        async throws
    {
        if protected {
            controller.terminal.send(txt: "blocked\n")
            try await waitFor("the session to need input") { controller.needsInput }
        } else {
            try await waitFor("the idle shell to establish its foreground group") {
                controller.terminal.process.running && !controller.requiresCloseConfirmation
            }
        }
    }

    private func expectQuitAfterExports(to destinations: [URL], in app: AppFixture) async throws {
        var replies: [Bool] = []
        let response = app.delegate.requestTermination { approved in
            #expect(destinations.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
            replies.append(approved)
        }
        #expect(response == .terminateLater)
        #expect(
            app.delegate.requestTermination { _ in Issue.record("Repeated quit replied") }
                == .terminateLater)
        if response == .terminateLater {
            runTerminationLoop { !replies.isEmpty }
        } else {
            try await waitFor("both exports to finish") {
                destinations.allSatisfy { FileManager.default.fileExists(atPath: $0.path) }
            }
        }
        #expect(replies == [true])
    }

    private func runTerminationLoop(until finished: () -> Bool) {
        let timer = Timer(timeInterval: 0.02, repeats: true) { _ in }
        let runLoop = RunLoop.main
        runLoop.add(timer, forMode: .modalPanel)
        defer { timer.invalidate() }
        let deadline = ContinuousClock.now + .seconds(5)
        while !finished() && ContinuousClock.now < deadline {
            runLoop.run(mode: .modalPanel, before: Date(timeIntervalSinceNow: 0.05))
        }
    }
}
