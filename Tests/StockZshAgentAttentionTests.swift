import AppKit
import Carbon.HIToolbox
import Darwin
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func stockZshShowsNeedsInputUntilTheForegroundAgentReportsWorking() async throws {
        let app = stockZshApp()
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let terminal = controller.terminal
        let shell = try await waitForStockZsh(terminal)
        let agent = try await startForegroundAgent("answered", in: controller)

        terminal.send(txt: "answer\n")
        try await waitFor("the agent to report working and clear Needs Input") {
            terminal.sessionStatuses.contains { $0.id == "answered" && $0.state == .working }
                && !controller.needsInput && controller.window?.tab.accessoryView == nil
        }
        #expect(terminal.process.foregroundJob()?.group == agent)
        terminal.send(txt: "finish\n")
        try await waitForShellForeground(terminal, shell: shell)
    }

    @Test(arguments: [true, false])
    func stockZshClearsNeedsInputWhenItsForegroundAgentExits(interrupted: Bool) async throws {
        let app = stockZshApp()
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let terminal = controller.terminal
        let shell = try await waitForStockZsh(terminal)
        let id = "reused"
        let originalAgent = try await startForegroundAgent(id, in: controller)

        if interrupted {
            try sendControlKey("c", character: "\u{3}", keyCode: kVK_ANSI_C, to: terminal)
        } else {
            terminal.send(txt: "finish\n")
        }
        try await waitForShellForeground(terminal, shell: shell)
        try await waitForStockZshAttentionToClear(in: controller)
        try await expectForegroundExitStatus(interrupted ? 130 : 0, in: terminal)

        let nextAgent = try await startForegroundAgent(id, in: controller)
        #expect(nextAgent != originalAgent)
        terminal.send(txt: "finish\n")
        try await waitForShellForeground(terminal, shell: shell)
        try await waitForStockZshAttentionToClear(in: controller)
    }

    @Test(arguments: [false, true])
    func stockZshKeepsAttentionForASuspendedPipelineAfterItsLeaderExits(history: Bool) async throws
    {
        let home = try makeLoginHistoryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let app = stockZshApp(historyHome: history ? home.path : nil)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let terminal = controller.terminal
        let shell = try await waitForStockZsh(terminal)
        let agent = try await startPipelineWithDepartingLeader(in: controller)
        let badge = try #require(controller.window?.tab.accessoryView)

        try await suspendStockZshAgent(terminal, shell: shell)
        _ = try await startForegroundAgent("unrelated", in: controller)
        terminal.send(txt: "finish\n")
        try await waitFor("the poll to clear only the unrelated job") {
            terminal.sessionStatuses.map(\.id) == ["suspended"]
        }
        #expect(controller.needsInput)
        #expect(controller.window?.tab.accessoryView === badge)

        try await resumeStockZshAgent(1, group: agent, in: terminal)
        #expect(controller.needsInput)
        #expect(controller.window?.tab.accessoryView === badge)
        terminal.send(txt: "finish\n")
        try await waitForShellForeground(terminal, shell: shell)
        try await waitForStockZshAttentionToClear(in: controller)
    }

    @Test
    func stockZshClearsEachSuspendedAgentReportWhenItsOwnJobExits() async throws {
        let app = stockZshApp()
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let terminal = controller.terminal
        let shell = try await waitForStockZsh(terminal)
        let first = try await startForegroundAgent("first", in: controller)
        try await suspendStockZshAgent(terminal, shell: shell)
        let second = try await startForegroundAgent("second", in: controller)
        try await suspendStockZshAgent(terminal, shell: shell)

        try await resumeStockZshAgent(1, group: first, in: terminal)
        terminal.send(txt: "refresh\n")
        try await waitFor("first agent to refresh its report") {
            controller.window?.title == "Agent refreshed"
        }
        terminal.send(txt: "finish\n")
        try await waitFor("only the second agent's report to remain") {
            terminal.sessionStatuses.map(\.id) == ["second"]
        }
        #expect(controller.needsInput && controller.window?.tab.accessoryView != nil)
        try await resumeStockZshAgent(2, group: second, in: terminal)
        terminal.send(txt: "finish\n")
        try await waitForShellForeground(terminal, shell: shell)
        try await waitForStockZshAttentionToClear(in: controller)
    }

    func stockZshApp(historyHome: String? = nil) -> AppFixture {
        var plan = ShellLaunchPlan(
            executable: "/bin/zsh", arguments: ["-f", "-i"], argumentZero: "zsh",
            directory: "/private/tmp")
        if let historyHome {
            plan = ShellLaunchPlan.login(shell: "/bin/zsh", homeDirectory: historyHome)
                .enablingHistory(.bundled(), zshDirectory: nil)
        }
        return AppFixture(plan) { frame in
            SwiftTermSession(
                frame: frame, parentEnvironment: ["HOME": historyHome ?? "/private/tmp"])
        }
    }

    func waitForStockZsh(_ terminal: LocalProcessTerminalView) async throws -> pid_t {
        terminal.send(txt: #"printf '%s-%s\n' stock-zsh ready"# + "\n")
        try await waitFor("stock zsh to print its ready marker") {
            stockZshTranscript(terminal).contains("stock-zsh-ready\n")
        }
        let shell = terminal.process.shellPid
        try #require(shell > 0)
        try await waitForShellForeground(terminal, shell: shell)
        return shell
    }

    private func startForegroundAgent(_ id: String, in controller: TerminalWindowController)
        async throws -> pid_t
    {
        let script = #"""
            printf "\033]7501;app=codex:state=blocked:kind=question:id=%s\007" "$1";
            IFS= read -r reply || exit 1;
            case "$reply" in
                answer) printf "\033]7501;app=codex:state=working:id=%s\007" "$1";;
                refresh) printf "\033]7501;app=codex:state=blocked:kind=permission:id=%s\007" "$1";
                    printf "\033]0;Agent refreshed\007";;
                *) exit 0;;
            esac;
            IFS= read -r finish
            """#.replacingOccurrences(of: "\n", with: " ")
        let terminal = controller.terminal
        terminal.send(txt: "/bin/sh -c '\(script)' stock-agent \(id)\n")
        try await waitFor("foreground agent \(id) to ask for input") {
            terminal.sessionStatuses.contains { $0.id == id && $0.state == .blocked }
                && controller.needsInput && controller.window?.tab.accessoryView != nil
        }
        let group = try #require(terminal.process.foregroundJob()?.group)
        try #require(group > 0 && group != terminal.process.shellPid)
        return group
    }

    private func suspendStockZshAgent(_ terminal: LocalProcessTerminalView, shell: pid_t)
        async throws
    {
        try sendControlKey("z", character: "\u{1A}", keyCode: kVK_ANSI_Z, to: terminal)
        try await waitForShellForeground(terminal, shell: shell)
    }

    private func resumeStockZshAgent(
        _ job: Int, group: pid_t, in terminal: LocalProcessTerminalView
    ) async throws {
        terminal.send(txt: "fg %\(job)\n")
        try await waitFor("zsh to resume foreground job \(job)") {
            terminal.process.foregroundJob()?.group == group
        }
    }

    private func sendControlKey(
        _ key: String, character: String, keyCode: Int, to terminal: LocalProcessTerminalView
    ) throws {
        let window = try #require(terminal.window)
        try #require(window.firstResponder === terminal)
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .control, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: character,
                charactersIgnoringModifiers: key, isARepeat: false, keyCode: UInt16(keyCode)))
        window.sendEvent(event)
    }

    func waitForStockZshAttentionToClear(in controller: TerminalWindowController)
        async throws
    {
        try await waitFor("Needs Input to clear while zsh remains alive") {
            !controller.needsInput && controller.window?.tab.accessoryView == nil
        }
    }

    private func startPipelineWithDepartingLeader(in controller: TerminalWindowController)
        async throws -> pid_t
    {
        let terminal = controller.terminal
        let command = #"""
            /bin/sh -c 'IFS= read -r depart </dev/tty' | /bin/sh -c '
            printf "%s-%s\n" pipeline ready; IFS= read -r gate || :;
            printf "\033]7501;state=blocked:id=suspended\007"; IFS= read -r finish </dev/tty'
            """#.replacingOccurrences(of: "\n", with: " ")
        terminal.send(txt: command + "\n")
        try await waitFor("the surviving pipeline stage to start") {
            stockZshTranscript(terminal).contains("pipeline-ready\n")
        }
        let group = try #require(terminal.process.foregroundJob()?.group)
        try #require(group != terminal.process.shellPid)
        terminal.send(txt: "depart\n")
        try await waitFor("the surviving pipeline stage to ask for input") {
            controller.needsInput && controller.window?.tab.accessoryView != nil
        }
        try await waitFor("the pipeline leader to be reaped") {
            Darwin.kill(group, 0) == -1 && errno == ESRCH
        }
        try #require(Darwin.kill(-group, 0) == 0)
        return group
    }

    private func waitForShellForeground(_ terminal: LocalProcessTerminalView, shell: pid_t)
        async throws
    {
        try await waitFor("the original zsh to own the foreground again") {
            terminal.process.running && terminal.process.shellPid == shell
                && terminal.process.foregroundJob()?.group == shell
                && terminal.terminalInputStateSnapshot()?.bracketedPasteMode == true
        }
    }

    private func expectForegroundExitStatus(_ status: Int, in terminal: LocalProcessTerminalView)
        async throws
    {
        terminal.send(txt: #"printf 'job-status:%s\n' "$?""# + "\n")
        try await waitFor("zsh to report the foreground job's exit status") {
            stockZshTranscript(terminal).contains("job-status:\(status)\n")
        }
    }

    private func stockZshTranscript(_ terminal: LocalProcessTerminalView) -> String {
        String(decoding: terminal.getBufferAsData(), as: UTF8.self)
    }
}
