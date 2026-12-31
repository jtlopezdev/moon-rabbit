import Darwin
import SwiftTerm
import Synchronization

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func waitsForATermIgnoringChildBeforeApprovingQuit(closeWindowFirst: Bool) async throws {
        let app = AppFixture(shellFixture("trap '' TERM HUP; printf 'ready\\n'; IFS= read -r line"))
        let controller = try #require(app.delegate.controllers.first)
        let terminal = controller.terminal
        defer {
            if terminal.process.running { terminal.send(txt: "finish\n") }
            app.close()
        }
        try await eventually(
            terminal.visibleLines.contains("ready") && !controller.requiresCloseConfirmation)
        let pid = terminal.process.shellPid
        if closeWindowFirst {
            try #require(controller.window).performClose(nil)
            #expect(app.delegate.controllers.isEmpty)
        }

        var replies: [Bool] = []
        let decision = app.delegate.requestTermination { approved in
            #expect(kill(pid, 0) == -1 && errno == ESRCH)
            replies.append(approved)
        }
        try #require(decision == .terminateLater)
        #expect(replies.isEmpty)
        runAppTerminationLoop { !replies.isEmpty }
        #expect(replies == [true])
    }

    @Test(arguments: [false, true])
    func quitUsesAnAppModalConfirmationWhenNoWindowCanHostASheet(approve: Bool) async throws {
        let (app, controller, window) = try AppFixture(ProgramBadgeFixture.shell).openWindow()
        try await controller.terminal.sendLine("blocked", until: controller.needsInput)
        window.orderOut(nil)

        let probe = QuitAlertProbe(approve: approve)
        let timer = Timer(timeInterval: 0.02, repeats: true) { _ in
            MainActor.assumeIsolated { probe.dismissIfPresented() }
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        defer { timer.invalidate() }
        var reply: Bool?
        try #require(app.delegate.requestTermination { reply = $0 } == .terminateLater)
        runAppTerminationLoop { reply != nil }
        #expect(probe.sawConfirmation)
        #expect(reply == approve)
        if !approve { #expect(controller.terminal.process.running) }
    }

    @Test
    func quitTimeoutKeepsTheAppAvailableAndCanBeRetried() throws {
        let defaults = AppFixture.isolatedDefaults()
        let sessions = CompositionSessions()
        let app = AppFixture(.emptyScript, defaults: defaults, makeSession: sessions.make).scoped()
        let reaped = Mutex(false)
        let first = try #require(sessions.created.first)
        first.childReaped = { reaped.withLock { $0 } }

        try timeOutQuit(app)
        #expect(defaults.data(forKey: "terminalWorkspace") == nil)
        #expect(first.isClosed)

        let window = try #require(app.delegate.controllers.first?.window)
        try expectQuitRecovery(in: window, status: "This session is closed.")
        try app.press(.newWindow, in: window)
        try #require(sessions.created.count == 2)
        #expect(sessions.created.last?.isRunning == true)
        reaped.withLock { $0 = true }
        try quitWorkspace(app)
        #expect(sessions.created.allSatisfy { $0.isClosed })
    }

    @Test
    func keepsTheQuitWorkspaceWhenAppKitChangesTheActiveWindowBeforeReaping() throws {
        let defaults = AppFixture.isolatedDefaults()
        let sessions = CompositionSessions(directory: "/private/tmp")
        let app = AppFixture(.emptyScript, defaults: defaults, makeSession: sessions.make).scoped()
        let firstWindow = try #require(app.delegate.controllers.first?.window)
        let selected = try app.open(.newWindow, in: firstWindow)
        let session = try #require(sessions.created.last)
        session.directory = "/private/etc"
        let reaped = Mutex(false)
        session.childReaped = { reaped.withLock { $0 } }
        try #require(selected.window).makeKeyAndOrderFront(nil)
        try #require(app.delegate.activeController === selected)

        var approved: Bool?
        try #require(app.delegate.requestTermination { approved = $0 } == .terminateLater)
        firstWindow.makeKeyAndOrderFront(nil)
        try #require(app.delegate.activeController?.window === firstWindow)
        #expect(defaults.data(forKey: "terminalWorkspace") == nil)
        reaped.withLock { $0 = true }
        runAppTerminationLoop { approved != nil }
        try #require(approved == true)
        app.delegate.applicationWillTerminate(.init(name: NSApplication.willTerminateNotification))
        let saved = try readQuitWorkspace(in: defaults)
        #expect(saved.groups.map(\.directories) == [["/private/tmp"], ["/private/etc"]])
        #expect(saved.frontGroup == 1)
    }

    @Test
    func quitCapturesTheShellDirectoryAfterConfirmation() async throws {
        let defaults = AppFixture.isolatedDefaults()
        let presenter = ClosePresenterFixture()
        let (app, controller) = try AppFixture(
            workspaceShell, closeConfirmation: presenter.confirmation, defaults: defaults
        ).openController()
        try await changeWorkspaceDirectory(in: controller.terminal, to: "/private/var")
        try await controller.terminal.sendLine("block", until: controller.needsInput)

        var approved: Bool?
        try #require(app.delegate.requestTermination { approved = $0 } == .terminateLater)
        #expect(presenter.prompts == [.quit(1)])
        try await changeWorkspaceDirectory(in: controller.terminal, to: "/private/etc")
        try presenter.takeReply()(true)
        runAppTerminationLoop { approved != nil }
        try #require(approved == true)

        app.delegate.applicationWillTerminate(.init(name: NSApplication.willTerminateNotification))
        let saved = try readQuitWorkspace(in: defaults)
        #expect(saved.groups.map(\.directories) == [["/private/etc"]])
    }

    func timeOutQuit(_ app: AppFixture) throws {
        var replies: [Bool] = []
        let start = ContinuousClock.now
        try #require(app.delegate.requestTermination { replies.append($0) } == .terminateLater)
        #expect(replies.isEmpty)
        runAppTerminationLoop { !replies.isEmpty }
        try #require(replies == [false])
        #expect(start.duration(to: .now) >= .seconds(2))
    }

    func readQuitWorkspace(in defaults: UserDefaults) throws -> TerminalWorkspaceSnapshot {
        let data = try #require(defaults.data(forKey: "terminalWorkspace"))
        return try JSONDecoder().decode(TerminalWorkspaceSnapshot.self, from: data)
    }

    func quitWorkspace(_ app: AppFixture) throws {
        var approved: Bool?
        let decision = app.delegate.requestTermination { approved = $0 }
        if decision == .terminateLater {
            runAppTerminationLoop { approved != nil }
            try #require(approved == true)
        } else {
            try #require(decision == .terminateNow)
        }
        let notification = Notification(
            name: NSApplication.willTerminateNotification, object: app.application)
        app.delegate.applicationWillTerminate(notification)
        app.delegate.applicationWillTerminate(notification)
    }
}

@MainActor
private final class QuitAlertProbe {
    let approve: Bool
    private(set) var sawConfirmation = false

    init(approve: Bool) { self.approve = approve }

    func dismissIfPresented() {
        let application = NSApplication.shared
        guard let window = application.modalWindow, let content = window.contentView else { return }
        sawConfirmation = textValues(in: content).contains("Quit Moon Rabbit?")
        if let button = alertButton(approve ? "Quit" : "Cancel", in: content) {
            button.performClick(nil)
        } else {
            application.abortModal()
        }
    }
}
