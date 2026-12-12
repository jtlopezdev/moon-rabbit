import Darwin
import Dispatch
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func stockZshClearsNeedsInputWhenTheNextJobImmediatelyTakesTheForeground() async throws {
        let app = stockZshApp()
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let terminal = controller.terminal
        let shell = try await waitForStockZsh(terminal)
        let command = #"""
            /bin/sh -c 'printf "\033]7501;state=blocked:id=first\007"; IFS= read -r finish'; /bin/sleep 20
            """#
        terminal.send(txt: command + "\n")
        try await waitFor("the first foreground job to mark its tab") {
            controller.needsInput && controller.window?.tab.accessoryView != nil
        }
        let first = try #require(terminal.process.foregroundJob()?.group)
        try #require(first != shell)

        terminal.send(txt: "finish\n")
        // Keep the main-actor poll from observing the brief handoff back to zsh.
        try whileHoldingMainActor("the second job to take over from the exited first job") {
            guard let group = terminal.process.foregroundJob()?.group else { return false }
            return group != first && group != shell && kill(-first, 0) == -1 && errno == ESRCH
        }
        try await waitForStockZshAttentionToClear(in: controller)
        #expect(terminal.process.foregroundJob()?.group != shell)
    }

    @Test
    func shellOwnershipSurvivesDescriptorDuplicationFailure() async throws {
        let delegate = ForegroundProcessDelegate()
        let process = LocalProcess(
            delegate: delegate,
            duplicatePrimary: { _ in
                errno = EMFILE
                return -1
            })
        defer { withExtendedLifetime(delegate) { process.terminate() } }
        try process.startProcessChecked(
            executable: "/bin/sh", args: ["-c", "IFS= read -r finish"],
            currentDirectory: "/private/tmp"
        ).get()
        let readForeground = process.makeForegroundProcessReader()
        try await waitFor("the shell to own its foreground") {
            guard let sample = readForeground() else { return false }
            return sample.foregroundGroup == sample.shellGroup
        }
        let sample = try #require(readForeground())
        let job = TerminalForegroundJob(
            shellPID: sample.shellPID, shellGroup: sample.shellGroup, group: sample.foregroundGroup)
        #expect(process.foregroundJob() == job)
        #expect(job.isShell)
    }

    @Test
    func drainingShellStillRequiresCloseConfirmation() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        let terminal = try #require(session.view as? LocalProcessTerminalView)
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
        _ plan: ShellLaunchPlan, in session: SwiftTermSession,
        terminal: LocalProcessTerminalView, verify: () -> Void
    ) async throws {
        let entered = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        terminal.process.drainTimeout = 8
        terminal.setProcessOutputHandler {
            entered.signal()
            _ = finished.wait(timeout: .now() + 8)
        }
        defer {
            terminal.setProcessOutputHandler(nil)
            finished.signal()
        }
        session.launch(plan)
        try await waitFor("the PTY output to reach the callback") { wasSignaled(entered) }
        #expect(session.foregroundActivity() == .shell)
        terminal.send(txt: "finish\n")
        try await waitFor("the reaper to enter the blocked drain") {
            terminal.process.shellPid == 0
        }
        try #require(terminal.process.running)
        verify()
    }

    private func wasSignaled(_ semaphore: DispatchSemaphore) -> Bool {
        semaphore.wait(timeout: .now()) == .success
    }
}

private final class ForegroundProcessDelegate: LocalProcessDelegate {
    func processTerminated(_ source: LocalProcess, exitCode: Int32?) {}
    func dataReceived(slice: ArraySlice<UInt8>) {}
    func getWindowSize() -> winsize { winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0) }
}
