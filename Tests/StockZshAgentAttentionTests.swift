import AppKit
import Carbon.HIToolbox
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
            terminal.programStatusRecords.contains { $0.id == "answered" && $0.state == .working }
                && !controller.needsInput && controller.window?.tab.accessoryView == nil
        }
        #expect(terminal.process.foregroundProcessGroup() == agent)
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

    @Test
    func stockZshKeepsNeedsInputWhileItsForegroundAgentIsSuspended() async throws {
        let app = stockZshApp()
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let terminal = controller.terminal
        let shell = try await waitForStockZsh(terminal)
        let agent = try await startForegroundAgent("suspended", in: controller)
        let badge = try #require(controller.window?.tab.accessoryView)

        try await suspendStockZshAgent(terminal, shell: shell)
        try await expectStockZshReportsSuspendedJob(terminal)
        try await finishUnrelatedStatusJob(in: controller, suspendedAgent: agent)
        // Keep the child stopped across multiple foreground polls.
        try await Task.sleep(for: .milliseconds(650))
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
            terminal.programStatusRecords.map(\.id) == ["second"]
        }
        #expect(controller.needsInput && controller.window?.tab.accessoryView != nil)
        try await resumeStockZshAgent(2, group: second, in: terminal)
        terminal.send(txt: "finish\n")
        try await waitForShellForeground(terminal, shell: shell)
        try await waitForStockZshAttentionToClear(in: controller)
    }

    private func stockZshApp() -> AppFixture {
        let plan = ShellLaunchPlan(
            executable: "/bin/zsh", arguments: ["-f", "-i"], argumentZero: "zsh",
            directory: "/private/tmp")
        return AppFixture(plan) { frame in
            SwiftTermSession(frame: frame, parentEnvironment: ["HOME": "/private/tmp"])
        }
    }

    private func waitForStockZsh(_ terminal: LocalProcessTerminalView) async throws -> pid_t {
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
            terminal.programStatusRecords.contains { $0.id == id && $0.state == .blocked }
                && controller.needsInput && controller.window?.tab.accessoryView != nil
        }
        let group = try #require(terminal.process.foregroundProcessGroup())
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
            terminal.process.foregroundProcessGroup() == group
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

    private func waitForStockZshAttentionToClear(in controller: TerminalWindowController)
        async throws
    {
        try await waitFor("Needs Input to clear while zsh remains alive") {
            !controller.needsInput && controller.window?.tab.accessoryView == nil
        }
    }

    private func expectStockZshReportsSuspendedJob(_ terminal: LocalProcessTerminalView)
        async throws
    {
        terminal.send(txt: #"jobs -s; printf '%s-%s\n' stopped-job checked"# + "\n")
        try await waitFor("zsh to list the suspended job") {
            let transcript = stockZshTranscript(terminal)
            return transcript.contains("stopped-job-checked\n")
                && transcript.split(whereSeparator: \.isNewline).contains {
                    $0.hasPrefix("[") && $0.contains("suspended")
                }
        }
    }

    private func finishUnrelatedStatusJob(
        in controller: TerminalWindowController, suspendedAgent: pid_t
    ) async throws {
        let command = #"""
            /bin/sh -c 'printf "\033]7501;app=claude-code:state=working:id=unrelated\007
            \033]0;Unrelated status reported\007"; IFS= read -r finish';
            printf '%s-%s\n' unrelated-job complete
            """#.replacingOccurrences(of: "\n", with: " ")
        let terminal = controller.terminal
        terminal.send(txt: command + "\n")
        // The title callback follows the status report on the main queue.
        try await waitFor("the unrelated foreground job to report working") {
            controller.window?.title == "Unrelated status reported"
                && terminal.programStatusRecords.contains {
                    $0.id == "unrelated" && $0.state == .working
                }
        }
        let group = try #require(terminal.process.foregroundProcessGroup())
        try #require(group != terminal.process.shellPid && group != suspendedAgent)
        terminal.send(txt: "finish\n")
        try await waitFor("zsh to finish the unrelated foreground command") {
            stockZshTranscript(terminal).contains("unrelated-job-complete\n")
        }
    }

    private func waitForShellForeground(_ terminal: LocalProcessTerminalView, shell: pid_t)
        async throws
    {
        try await waitFor("the original zsh to own the foreground again") {
            terminal.process.running && terminal.process.shellPid == shell
                && terminal.process.foregroundProcessGroup() == shell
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
