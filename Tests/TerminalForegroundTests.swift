import Darwin
import Dispatch

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func stockZshClearsNeedsInputWhenTheNextJobImmediatelyTakesTheForeground() async throws {
        let (_, controller) = try stockZshApp().openController()
        let terminal = controller.terminal
        let shell = try await terminal.waitForStockZsh()
        let command = #"""
            /bin/sh -c 'printf "\033]7501;state=blocked:id=first\007"; IFS= read -r finish'; /bin/sleep 20
            """#
        terminal.send(txt: command + "\n")
        try await eventually(controller.needsInput && controller.window?.tab.accessoryView != nil)
        let first = try #require(terminal.process.foregroundJob()?.group)
        try #require(first != shell)

        terminal.send(txt: "finish\n")
        // Keep the main-actor poll from observing the brief handoff back to zsh.
        try whileHoldingMainActor("the second job to take over from the exited first job") {
            guard let group = terminal.process.foregroundJob()?.group else { return false }
            return group != first && group != shell && kill(-first, 0) == -1 && errno == ESRCH
        }
        try await controller.waitForStockZshAttentionToClear()
        #expect(terminal.process.foregroundJob()?.group != shell)
    }

    @Test
    func shellOwnershipSurvivesDescriptorDuplicationFailure() async throws {
        // The native reader samples the protected original descriptor, so it
        // can be created even before a PTY exists to duplicate.
        let session = PrismSession.child()
        let readForeground = session.process.makeForegroundJobReader()
        #expect(readForeground() == nil)
        try await session.launch(.prompt("ready"), until: "ready", for: "shell ownership")
        let sample = try #require(readForeground())
        #expect(sample == session.process.foregroundJob())
        #expect(sample.isShell)
        session.close()
        try await waitFor("reap the shell") { session.process.shellPid == 0 }
        #expect(readForeground() == nil)
    }

    @Test
    func drainingShellStillRequiresCloseConfirmation() async throws {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect).scoped()
        let terminal = try #require(session.view as? PrismTerminalView)
        let plan = shellFixture("/bin/stty -echo && printf 'ready\\n'; IFS= read -r finish")
        let pane = TerminalPane(session: session)
        pane.prepare(plan)
        try await withDrainingShell(plan, in: session, terminal: terminal) {
            #expect(pane.sampleShellDirectory() == nil)
            #expect(pane.captureWorkspaceDirectory() == plan.directory)
            #expect(session.foregroundActivity() == .unknown)
            #expect(session.closeActivity().requiresConfirmation(needsInput: false))
        }

        try await waitFor("the process to finish draining") { !terminal.process.running }
        #expect(session.foregroundActivity() == .inactive)
    }

    private func withDrainingShell(
        _ plan: ShellLaunchPlan, in session: PrismSession,
        terminal: PrismTerminalView, verify: () -> Void
    ) async throws {
        let entered = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        defer { finished.signal() }
        let started = terminal.process.start(
            plan, environment: ShellEnvironment.entries(inheriting: [:]),
            size: winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0),
            receive: { _ in
                entered.signal()
                _ = finished.wait(timeout: .now() + 8)
            }, finish: { _ in })
        try #require(started)
        try await waitFor("the PTY output to reach the callback") { wasSignaled(entered) }
        #expect(session.foregroundActivity() == .shell)
        terminal.process.write([13]) { _ in }
        try await eventually(terminal.process.shellPid == 0)
        try #require(terminal.process.running)
        verify()
    }

    private func wasSignaled(_ semaphore: DispatchSemaphore) -> Bool {
        semaphore.wait(timeout: .now()) == .success
    }
}
