import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [true, false])
    func codexQuestionShowsOnTheBackgroundTab(titleFirst: Bool) async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let window = try #require(first.window)
        try await ProgramBadgeFixture.writeLine("ready", in: first.terminal)
        let second = try await openProgramBadgeTestTab(from: window, in: app)
        let selected = try #require(second.window)
        first.terminal.send(txt: titleFirst ? "codex-question\n" : "codex-working\n")
        try await ProgramBadgeFixture.writeLine("reported", in: first.terminal)
        #expect(window.tab.accessoryView == nil)
        first.terminal.send(txt: titleFirst ? "codex-working\n" : "codex-question\n")
        let badge = try await awaitVisibleBadge("Needs Input", on: window, shownIn: selected)
        #expect(first.terminal.sessionStatuses.contains { $0.state == .working && $0.needsInput })
        #expect(selected.tab.accessoryView == nil)

        first.terminal.send(txt: "codex-question-blink\n")
        try await waitFor("Codex's title to blink") { window.title.hasPrefix("[ . ]") }
        #expect(window.tab.accessoryView === badge)
        try await app.selectOtherNativeTab(window)
        _ = try await awaitVisibleBadge("Needs Input", on: window, shownIn: window)
        first.terminal.send(txt: titleFirst ? "codex-answer\n" : "codex-clear\n")
        try await awaitBadgeRemoval(badge, from: window)
        #expect(!first.needsInput)
    }

    @Test
    func codexTitleStopsDemandingInputWhenTheForegroundJobExits() async throws {
        let app = stockZshApp()
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let terminal = controller.terminal
        let shell = try await waitForStockZsh(terminal)
        let command = #"""
            /bin/sh -c 'printf "\033]7501;state=working:app=codex\007";
            printf "\033]0;[ ! ] Action Required | Fixture question\007"; IFS= read -r answer'
            """#.replacingOccurrences(of: "\n", with: " ")
        terminal.send(txt: command + "\n")
        try await waitFor("the foreground job to request input in its title") {
            controller.window?.tab.accessoryView?.accessibilityLabel() == "Needs Input"
        }
        #expect(terminal.process.foregroundProcessGroup() != shell)
        terminal.send(txt: "finish\n")
        try await waitForStockZshAttentionToClear(in: controller)
        #expect(terminal.process.foregroundProcessGroup() == shell)
        #expect(terminal.process.running)
    }
}

extension TerminalWindowTests {
    @Test
    func parentPromptMarkerClearsTheExitedChildsLastReport() async throws {
        let app = AppFixture(nestedAgentFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try await waitFor("the nested child to request input") { window.tab.accessoryView != nil }
        controller.terminal.send(txt: "finish\n")
        try await waitFor("the parent shell to resume") { window.title == "Parent ready" }
        #expect(controller.needsInput)
        #expect(window.tab.accessoryView != nil)

        controller.terminal.send(txt: "repaint\n")
        try await waitFor("the parent prompt to repaint") { window.title == "Parent repaint" }
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Needs Input")

        controller.terminal.send(txt: "prompt\n")
        try await waitFor("the new primary prompt to clear the badge") {
            !controller.needsInput && window.tab.accessoryView == nil
        }
        #expect(controller.terminal.process.running)
    }

    private var nestedAgentFixture: ShellLaunchPlan {
        let child = #"printf '\033]7501;app=codex:state=blocked\007'; IFS= read -r answer"#
        let parent = #"""
            printf '\033]133;A\007'
            /bin/sh -c "$1" || exit 1
            printf '\033]0;Parent ready\007$ '
            IFS= read -r command || exit 1
            printf '\033]133;A;k=r\007\033]0;Parent repaint\007$ '
            IFS= read -r command || exit 1
            printf '\033]133;D\007\033]133;A\007$ '
            IFS= read -r command
            """#
        return ShellLaunchPlan(
            executable: "/bin/sh", arguments: ["-c", parent, "sh", child], argumentZero: "sh",
            directory: "/private/tmp")
    }

    @Test
    func answersTheProgramStatusProbeBeforeShowingNeedsInput() async throws {
        let script = #"""
            mode=$(/bin/stty -g) || exit 1
            /bin/stty -echo -icanon min 1 time 0 || exit 1
            expected=$(printf '\033]7501;?\033\\')
            printf '%s' "$expected"
            reply=$(/bin/dd bs=1 count="${#expected}" 2>/dev/null)
            /bin/stty "$mode" || exit 1
            [ "$reply" = "$expected" ] || exit 1
            printf '\033]7501;state=blocked:app=claude-code:kind=question\033\\'
            IFS= read -r input
            """#
        let app = AppFixture(shellFixture(script))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try await waitFor("program reporting Needs Input after the capability reply") {
            controller.needsInput && window.tab.accessoryView != nil
        }
    }

    @Test
    func reportsCodexInputAndClearsWhenWorkResumes() async throws {
        let app = AppFixture(statusFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        #expect(window.tab.accessoryView == nil)
        let title = "Deep work"
        controller.simulateTerminalTitle(title)
        window.setContentSize(NSSize(width: window.minSize.width, height: 400))

        sendStatus("state=blocked:app=codex:kind=permission:id=startup/trust", to: controller)
        try await waitFor("Codex requesting input") {
            controller.needsInput && window.tab.accessoryView != nil
        }
        let marker = try #require(window.tab.accessoryView)
        #expect(marker.accessibilityLabel() == "Needs Input")
        #expect(window.subtitle == "Needs Input")
        #expect(window.title == title)
        try expectCenteredWindowTitle(
            "\(title) – Needs Input", in: window, truncating: .byTruncatingHead)

        sendStatus("state=working:app=codex:id=startup/trust", to: controller)
        try await waitFor("Codex working") {
            !controller.needsInput && window.tab.accessoryView == nil
        }
        #expect(window.subtitle.isEmpty)
        try expectCenteredWindowTitle(title, in: window)
    }

    @Test
    func genericProgramNeedsInputClearsOnExit() async throws {
        let app = AppFixture(statusFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)

        sendStatus("app=another-program:state=blocked", to: controller)
        try await waitFor("the generic program to request input") {
            controller.terminal.sessionStatuses.first?.app == "another-program"
                && controller.needsInput
                && window.tab.accessoryView?.accessibilityLabel() == "Needs Input"
        }
        sendStatus("exit", to: controller)
        try await waitFor("the generic program to exit") {
            !controller.terminal.process.running && !controller.needsInput
                && window.tab.accessoryView == nil
        }
        #expect(controller.terminal.sessionStatuses.isEmpty)
    }

    @Test
    func blockedReportImmediatelyAfterThePromptStillNeedsInput() async throws {
        let script = #"""
            printf '\033]7501;app=codex:state=blocked:id=old\007'
            IFS= read -r line || exit 1
            printf '\033]133;A\007\033]7501;app=claude-code:state=blocked:id=new\007'
            IFS= read -r line
            """#
        let controller = TerminalWindowController()
        let window = try #require(controller.window)
        defer { window.close() }
        controller.open(shellFixture(script))
        try await waitFor("Codex to block before the prompt") {
            controller.needsInput && window.tab.accessoryView != nil
        }
        controller.terminal.send(txt: "continue\n")
        try await waitFor("Claude Code to block after the prompt") {
            controller.terminal.sessionStatuses.first?.app == "claude-code"
                && controller.needsInput && window.tab.accessoryView != nil
        }
        #expect(controller.terminal.sessionStatuses.count == 1)
    }

    var statusFixture: ShellLaunchPlan {
        let script = #"""
            while IFS= read -r report; do
                if [ "$report" = exit ]; then exit; fi
                printf '\033]7501;%s\033\\' "$report"
            done
            """#
        return shellFixture(script)
    }

    func sendStatus(_ report: String, to controller: TerminalWindowController) {
        controller.terminal.send(txt: report + "\n")
    }
}

extension TerminalWindowTests {
    @Test(arguments: ["/bin/sh", "/bin/sh/moon-rabbit-missing-shell"])
    func displaysStatus127WhenExecFailsOrTheShellReturnsIt(executable: String) async throws {
        let controller = TerminalWindowController()
        let window = try #require(controller.window)
        defer { window.close() }
        controller.open(
            ShellLaunchPlan(
                executable: executable, arguments: ["-c", "exit 127"], argumentZero: "sh",
                directory: "/private/tmp"))
        try await waitFor("shell exit status") {
            window.title == "Moon Rabbit — Shell exited (status 127)"
        }
        #expect(window.isVisible)
        controller.open(statusFixture)
        #expect(!controller.terminal.process.running)
        #expect(window.title == "Moon Rabbit — Shell exited (status 127)")
    }
}
