import Carbon.HIToolbox
import Darwin
import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func stockZshShowsNeedsInputUntilTheForegroundAgentReportsWorking() async throws {
        let (_, controller) = try stockZshApp().openController()
        let terminal = controller.terminal
        let shell = try await terminal.waitForStockZsh()
        let agent = try await controller.startForegroundAgent("answered")

        terminal.send(txt: "answer\n")
        try await waitFor("the agent to report working and clear Needs Input") {
            terminal.sessionStatuses.contains { $0.id == "answered" && $0.state == .working }
                && !controller.needsInput && controller.window?.tab.accessoryView == nil
        }
        #expect(terminal.process.foregroundJob()?.group == agent)
        terminal.send(txt: "finish\n")
        try await terminal.waitForShellForeground(shell: shell)
    }

    @Test(arguments: [true, false])
    func stockZshClearsNeedsInputWhenItsForegroundAgentExits(interrupted: Bool) async throws {
        let (_, controller) = try stockZshApp().openController()
        let terminal = controller.terminal
        let shell = try await terminal.waitForStockZsh()
        let id = "reused"
        let originalAgent = try await controller.startForegroundAgent(id)

        if interrupted {
            try terminal.sendControlKey("c", character: "\u{3}", keyCode: kVK_ANSI_C)
        } else {
            terminal.send(txt: "finish\n")
        }
        try await terminal.waitForShellForeground(shell: shell)
        try await controller.waitForStockZshAttentionToClear()
        try await terminal.expectForegroundExitStatus(interrupted ? 130 : 0)

        let nextAgent = try await controller.startForegroundAgent(id)
        #expect(nextAgent != originalAgent)
        terminal.send(txt: "finish\n")
        try await terminal.waitForShellForeground(shell: shell)
        try await controller.waitForStockZshAttentionToClear()
    }

    @Test(arguments: [false, true])
    func stockZshKeepsAttentionForASuspendedPipelineAfterItsLeaderExits(history: Bool) async throws
    {
        let home = try temporaryHome()
        let app = stockZshApp(historyHome: history ? home.path : nil).scoped()
        let controller = try #require(app.delegate.controllers.first)
        let terminal = controller.terminal
        let shell = try await terminal.waitForStockZsh()
        let agent = try await controller.startPipelineWithDepartingLeader()
        let badge = try #require(controller.window?.tab.accessoryView)

        try await terminal.suspendStockZshAgent(shell: shell)
        _ = try await controller.startForegroundAgent("unrelated")
        terminal.send(txt: "finish\n")
        try await eventually(terminal.sessionStatuses.map(\.id), equals: ["suspended"])
        #expect(controller.needsInput)
        #expect(controller.window?.tab.accessoryView === badge)

        try await terminal.resumeStockZshAgent(1, group: agent)
        #expect(controller.needsInput)
        #expect(controller.window?.tab.accessoryView === badge)
        terminal.send(txt: "finish\n")
        try await terminal.waitForShellForeground(shell: shell)
        try await controller.waitForStockZshAttentionToClear()
    }

    @Test
    func stockZshClearsEachSuspendedAgentReportWhenItsOwnJobExits() async throws {
        let (_, controller) = try stockZshApp().openController()
        let terminal = controller.terminal
        let shell = try await terminal.waitForStockZsh()
        let first = try await controller.startForegroundAgent("first")
        try await terminal.suspendStockZshAgent(shell: shell)
        let second = try await controller.startForegroundAgent("second")
        try await terminal.suspendStockZshAgent(shell: shell)

        try await terminal.resumeStockZshAgent(1, group: first)
        try await terminal.sendLine("refresh", until: controller.window?.title == "Agent refreshed")
        terminal.send(txt: "finish\n")
        try await eventually(terminal.sessionStatuses.map(\.id), equals: ["second"])
        #expect(controller.needsInput && controller.window?.tab.accessoryView != nil)
        try await terminal.resumeStockZshAgent(2, group: second)
        terminal.send(txt: "finish\n")
        try await terminal.waitForShellForeground(shell: shell)
        try await controller.waitForStockZshAttentionToClear()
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
}

extension LocalProcessTerminalView {
    func waitForStockZsh() async throws -> pid_t {
        send(txt: #"printf '%s-%s\n' stock-zsh ready"# + "\n")
        try await expectOutput("stock-zsh-ready\n", in: transcript)
        let shell = process.shellPid
        try #require(shell > 0)
        try await waitForShellForeground(shell: shell)
        return shell
    }

    fileprivate func suspendStockZshAgent(shell: pid_t) async throws {
        try sendControlKey("z", character: "\u{1A}", keyCode: kVK_ANSI_Z)
        try await waitForShellForeground(shell: shell)
    }

    fileprivate func resumeStockZshAgent(_ job: Int, group: pid_t) async throws {
        send(txt: "fg %\(job)\n")
        try await eventually(process.foregroundJob()?.group, equals: group)
    }

    fileprivate func sendControlKey(_ key: String, character: String, keyCode: Int) throws {
        let window = try #require(self.window)
        try #require(window.firstResponder === self)
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .control, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: character,
                charactersIgnoringModifiers: key, isARepeat: false, keyCode: UInt16(keyCode)))
        window.sendEvent(event)
    }

    fileprivate func waitForShellForeground(shell: pid_t) async throws {
        try await waitFor("the original zsh to own the foreground again") {
            process.running && process.shellPid == shell
                && process.foregroundJob()?.group == shell
                && terminalInputStateSnapshot()?.bracketedPasteMode == true
        }
    }

    fileprivate func expectForegroundExitStatus(_ status: Int) async throws {
        send(txt: #"printf 'job-status:%s\n' "$?""# + "\n")
        try await expectOutput("job-status:\(status)\n", in: transcript)
    }
}

extension TerminalWindowController {
    fileprivate func startForegroundAgent(_ id: String) async throws -> pid_t {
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
        let terminal = self.terminal
        terminal.send(txt: "/bin/sh -c '\(script)' stock-agent \(id)\n")
        try await waitFor("foreground agent \(id) to ask for input") {
            terminal.sessionStatuses.contains { $0.id == id && $0.state == .blocked }
                && needsInput && window?.tab.accessoryView != nil
        }
        let group = try #require(terminal.process.foregroundJob()?.group)
        try #require(group > 0 && group != terminal.process.shellPid)
        return group
    }

    func waitForStockZshAttentionToClear() async throws {
        try await eventually(!needsInput && window?.tab.accessoryView == nil)
    }

    fileprivate func startPipelineWithDepartingLeader() async throws -> pid_t {
        let terminal = self.terminal
        let command = #"""
            /bin/sh -c 'IFS= read -r depart </dev/tty' | /bin/sh -c '
            printf "%s-%s\n" pipeline ready; IFS= read -r gate || :;
            printf "\033]7501;state=blocked:id=suspended\007"; IFS= read -r finish </dev/tty'
            """#.replacingOccurrences(of: "\n", with: " ")
        terminal.send(txt: command + "\n")
        try await expectOutput("pipeline-ready\n", in: terminal.transcript)
        let group = try #require(terminal.process.foregroundJob()?.group)
        try #require(group != terminal.process.shellPid)
        terminal.send(txt: "depart\n")
        try await eventually(needsInput && window?.tab.accessoryView != nil)
        try await eventually(Darwin.kill(group, 0) == -1 && errno == ESRCH)
        try #require(Darwin.kill(-group, 0) == 0)
        return group
    }
}
