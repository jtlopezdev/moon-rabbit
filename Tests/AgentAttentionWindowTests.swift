@testable import MoonRabbit

extension TerminalWindowTests {
    // Each row specifies a report, the badge it creates and the program event that retires it.
    @Test(arguments: [
        ("blocked", "Needs Input", "working"),
        ("done-and-prompt", "Result Ready", "idle"),
        ("codex-question", "Needs Input", "codex-answer"),
        ("codex-working", "Needs Input", "codex-clear"),
        ("codex-question", "Needs Input", "codex-clear"),
        ("codex-working", "Needs Input", "codex-answer"),
    ])
    func programOwnsBadgeAcrossTabSelection(report: String, label: String, end: String) async throws
    {
        let (app, first, window) = try AppFixture(ProgramBadgeFixture.shell).openWindow()
        let terminal = first.terminal
        try await ProgramBadgeFixture.writeLine("ready", in: terminal)
        let other = try await openProgramBadgeTestTab(from: window, in: app)
        let selected = try #require(other.window)
        let badge = try await first.reportBadge(report, label: label, behind: other)
        try await app.selectOtherNativeTab(window)
        let visible = try await window.awaitVisibleBadge(label, shownIn: window)
        #expect(visible === badge)
        if end == "idle" {
            try await app.selectOtherNativeTab(selected)
            _ = try await window.awaitVisibleBadge(label, shownIn: selected)
            terminal.feed(text: "\u{1B}]7501;state=idle\u{7}")
        } else {
            terminal.send(txt: end + "\n")
        }
        try await window.awaitBadgeRemoval(badge)
        #expect(!first.needsInput && window.subtitle.isEmpty)
    }

    @Test
    func codexTitleStopsDemandingInputWhenTheForegroundJobExits() async throws {
        let (_, controller) = try stockZshApp().openController()
        let terminal = controller.terminal
        let shell = try await terminal.waitForStockZsh()
        let command = #"""
            /bin/sh -c 'printf "\033]7501;state=working:app=codex\007";
            printf "\033]0;[ ! ] Action Required | Fixture question\007"; IFS= read -r answer'
            """#.replacingOccurrences(of: "\n", with: " ")
        terminal.send(txt: command + "\n")
        try await waitFor("the foreground job to request input in its title") {
            controller.window?.tab.accessoryView?.accessibilityLabel() == "Needs Input"
        }
        #expect(terminal.process.foregroundJob()?.group != shell)
        terminal.send(txt: "finish\n")
        try await controller.waitForStockZshAttentionToClear()
        #expect(terminal.process.foregroundJob()?.group == shell)
        #expect(terminal.process.running)
    }
}

extension TerminalWindowTests {
    @Test
    func parentPromptMarkerClearsTheExitedChildsLastReport() async throws {
        let (_, controller, window) = try HostedCommandWindow(nestedAgentFixture).openWindow()
        try await waitFor("the nested child to request input") { window.tab.accessoryView != nil }
        try await controller.terminal.sendLine("finish", until: window.title == "Parent ready")
        #expect(controller.needsInput)
        #expect(window.tab.accessoryView != nil)

        try await controller.terminal.sendLine("repaint", until: window.title == "Parent repaint")
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Needs Input")

        controller.terminal.send(txt: "prompt\n")
        try await eventually(!controller.needsInput && window.tab.accessoryView == nil)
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
        let (_, controller, window) = try HostedCommandWindow(shellFixture(script)).openWindow()
        try await eventually(controller.needsInput && window.tab.accessoryView != nil)
    }

    @Test
    func reportsCodexInputAndClearsWhenWorkResumes() async throws {
        let (_, controller, window) = try HostedCommandWindow(statusFixture).openWindow()
        #expect(window.tab.accessoryView == nil)
        let title = "Deep work"
        controller.simulateTerminalTitle(title)
        window.setContentSize(NSSize(width: window.minSize.width, height: 400))

        controller.sendStatus("state=blocked:app=codex:kind=permission:id=startup/trust")
        try await eventually(controller.needsInput && window.tab.accessoryView != nil)
        let marker = try #require(window.tab.accessoryView)
        #expect(marker.accessibilityLabel() == "Needs Input")
        #expect(window.subtitle == "Needs Input")
        #expect(window.title == title)
        try window.expectCenteredWindowTitle(
            "\(title) – Needs Input", truncating: .byTruncatingHead)

        controller.sendStatus("state=working:app=codex:id=startup/trust")
        try await eventually(!controller.needsInput && window.tab.accessoryView == nil)
        #expect(window.subtitle.isEmpty)
        try window.expectCenteredWindowTitle(title)
    }

    @Test
    func genericProgramNeedsInputClearsOnExit() async throws {
        let (_, controller, window) = try HostedCommandWindow(statusFixture).openWindow()

        controller.sendStatus("app=another-program:state=blocked")
        try await waitFor("the generic program to request input") {
            controller.terminal.sessionStatuses.first?.app == "another-program"
                && controller.needsInput
                && window.tab.accessoryView?.accessibilityLabel() == "Needs Input"
        }
        controller.sendStatus("exit")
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
        let (_, controller, window) = try HostedCommandWindow(shellFixture(script)).openWindow()
        try await eventually(controller.needsInput && window.tab.accessoryView != nil)
        controller.terminal.send(txt: "continue\n")
        try await waitFor("Claude Code to block after the prompt") {
            controller.terminal.sessionStatuses.first?.app == "claude-code"
                && controller.needsInput && window.tab.accessoryView != nil
        }
        #expect(controller.terminal.sessionStatuses.count == 1)
    }
}

extension TerminalWindowTests {
    @Test(arguments: ["/bin/sh", "/bin/sh/moon-rabbit-missing-shell"])
    func displaysStatus127WhenExecFailsOrTheShellReturnsIt(executable: String) async throws {
        let controller = TerminalWindowController()
        let window = try #require(controller.window).scoped()
        controller.open(
            ShellLaunchPlan(
                executable: executable, arguments: ["-c", "exit 127"], argumentZero: "sh",
                directory: "/private/tmp"))
        let result = executable == "/bin/sh" ? "exited (status 127)" : "launch failed"
        try await eventually(window.title, equals: "Moon Rabbit — Shell \(result)")
        #expect(window.isVisible)
        controller.open(statusFixture)
        #expect(!controller.terminal.process.running)
        #expect(window.title == "Moon Rabbit — Shell \(result)")
    }
}

let statusFixture = shellFixture(
    #"""
    while IFS= read -r report; do
        if [ "$report" = exit ]; then exit; fi
        printf '\033]7501;%s\033\\' "$report"
    done
    """#)

extension TerminalWindowController {
    fileprivate func reportBadge(
        _ report: String, label: String, behind other: TerminalWindowController
    ) async throws -> NSView {
        let window = try #require(self.window)
        let selected = try #require(other.window)
        let terminal = self.terminal
        terminal.send(txt: report + "\n")
        let codex = report.hasPrefix("codex-")
        if codex {
            try await ProgramBadgeFixture.writeLine("reported", in: terminal)
            #expect(window.tab.accessoryView == nil)
            terminal.send(txt: report == "codex-question" ? "codex-working\n" : "codex-question\n")
        }
        let badge = try await window.awaitVisibleBadge(label, shownIn: selected)
        #expect(selected.tab.accessoryView == nil)
        if codex {
            #expect(terminal.sessionStatuses.contains { $0.state == .working && $0.needsInput })
            try await terminal.sendLine(
                "codex-question-blink", until: window.title.hasPrefix("[ . ]"))
        } else if report == "done-and-prompt" {
            #expect(other.terminal.sessionStatuses.isEmpty)
            try await eventually(window.title, equals: "Fixture shell prompt")
        }
        #expect(window.tab.accessoryView === badge)
        return badge
    }

    func sendStatus(_ report: String) {
        terminal.send(txt: report + "\n")
    }
}
