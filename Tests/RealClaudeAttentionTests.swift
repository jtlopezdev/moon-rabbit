@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(
        .enabled(
            if: ProcessInfo.processInfo.environment["MOON_RABBIT_CLAUDE_SMOKE_LAUNCHER"] != nil))
    func realClaudeQuestionLifecycleInZsh() async throws {
        let environment = ProcessInfo.processInfo.environment
        let directory = try #require(environment["MOON_RABBIT_CLAUDE_SMOKE_DIRECTORY"])
        let board = NSPasteboard.withUniqueName()
        let changes = board.changeCount
        let writes = AgentSmokeWrites()
        let app = makeAgentSmokeApp(in: directory, pasteboard: board, writes: writes)
        defer {
            app.close()
            board.releaseGlobally()
        }
        let other = try #require(app.delegate.controllers.first?.window)
        let claude = try await openProgramBadgeTestTab(from: other, in: app)
        let shared = try await app.launchClaude(in: claude, writes: writes)
        // Claude collapses an eight-line paste. The fixture validates its expanded contents.
        try await shared.insert(in: claude, collapsedPreview: "[Pasted text #1 +7 lines]")
        try #require(board.changeCount == changes)
        try await app.submitClaudePrompt(in: claude, directory: directory)
        let runs = try await shared.rerun()
        let badge = try await app.releaseClaudeQuestion(
            in: claude, switchingTo: other, directory: directory)
        try runs.verifyReadings()
        try await app.answerClaudeQuestion(in: claude, from: other)
        try await shared.checkReply(runs, finishSourceCommand: true)
        #expect(board.changeCount == changes)
        try await app.exitClaude(in: claude)
        #expect(badge.window == nil)
    }
}

extension AppFixture {
    fileprivate func launchClaude(in claude: TerminalWindowController, writes: AgentSmokeWrites)
        async throws -> AgentSharedSelection
    {
        let launcher = try #require(
            ProcessInfo.processInfo.environment["MOON_RABBIT_CLAUDE_SMOKE_LAUNCHER"])
        let source = #"printf 'private-sentinel\ncache miss\nretry later\nprivate-sentinel\n'"#
        claude.prism.sendText(source + "\r")
        try await waitForAgentSmoke("the shell output to share", in: claude) {
            claude.prism.string.contains(
                "private-sentinel\ncache miss\nretry later\nprivate-sentinel")
        }
        try AgentSharedSelection.split(claude, app: self)
        let command = #"printf '\033[2J\033[H'; "# + agentSmokeShellCommand(launcher)
        claude.prism.sendText(command + "\r")
        try await waitForAgentSmoke("Claude to negotiate program status", in: claude) {
            claude.prism.sessionStatuses.contains {
                $0.app == "claude-code" && $0.state == .idle
            }
                && agentSmokeTranscript(claude).contains("Claude Code")
        }
        #expect(claude.window?.tab.accessoryView == nil)
        return try await AgentSharedSelection(
            app: self, agent: claude, question: "!Why did the cache retry?", writes: writes)
    }

    fileprivate func submitClaudePrompt(in claude: TerminalWindowController, directory: String)
        async throws
    {
        let workspace = URL(fileURLWithPath: directory)
        let received = workspace.appending(path: "received-question")
        try #require(!FileManager.default.fileExists(atPath: received.path))
        try #require(
            claude.prism.sessionStatuses.contains {
                $0.app == "claude-code" && $0.state == .idle
            })
        try type(.enter, in: claude.prism)
        try await waitForAgentSmoke("the submitted Claude prompt", in: claude) {
            FileManager.default.fileExists(atPath: received.path)
        }
        try #require(!claude.needsInput)
    }

    fileprivate func releaseClaudeQuestion(
        in claude: TerminalWindowController, switchingTo other: NSWindow, directory: String
    ) async throws -> NSView {
        let window = try #require(claude.window)
        try await selectOtherNativeTab(other)
        let workspace = URL(fileURLWithPath: directory)
        try #require(!claude.needsInput)
        // Release the response only after the other native tab has become selected.
        let gate = workspace.appending(path: "release-question")
        try Data().write(to: gate, options: .atomic)
        try await waitForAgentSmoke(
            "Claude to display its question in the background tab", in: claude
        ) {
            claude.prism.sessionStatuses.contains {
                $0.app == "claude-code" && $0.state == .blocked
            } && agentSmokeTranscript(claude).contains("Choose a fixture color.")
                && agentSmokeTranscript(claude).contains("Enter to select")
        }
        try #require(other.tabGroup?.selectedWindow === other)
        return try await window.awaitVisibleBadge("Needs Input · Right pane", shownIn: other)
    }

    fileprivate func answerClaudeQuestion(in claude: TerminalWindowController, from other: NSWindow)
        async throws
    {
        let window = try #require(claude.window)
        try press(.jumpToAgent, in: other)
        try await waitFor("the shortcut to focus Claude’s terminal") {
            other.tabGroup?.selectedWindow === window && window.firstResponder === claude.prism
        }
        // Claude Code 2.1.337 briefly ignores keys after rendering the question.
        try await Task.sleep(for: .seconds(1))
        try type(.enter, in: claude.prism)
        try await waitForAgentSmoke("Claude to acknowledge the selected answer", in: claude) {
            !claude.needsInput
                && agentSmokeTranscript(claude).contains("Claude fixture accepted Blue.")
                && claude.prism.sessionStatuses.contains {
                    $0.app == "claude-code" && $0.state == .done
                }
        }
        _ = try await window.awaitVisibleBadge("Result Ready", shownIn: window)
    }

    fileprivate func exitClaude(in claude: TerminalWindowController) async throws {
        try await submitClaudeLine("/exit", in: claude)
        try await waitForAgentSmoke("the original zsh to resume after Claude exits", in: claude) {
            agentSmokeTranscript(claude).contains("Agent shell returned: 0")
                && claude.prism.sessionStatuses.isEmpty
                && claude.window?.tab.accessoryView == nil
        }
        claude.prism.sendText(#"printf '%s-%s\n' 'shell' 'responsive'"# + "\r")
        try await waitForAgentSmoke("zsh to execute another command", in: claude) {
            agentSmokeTranscript(claude).contains("shell-responsive")
        }
    }

    fileprivate func submitClaudeLine(_ text: String, in claude: TerminalWindowController)
        async throws
    {
        claude.prism.sendText(text)
        try await waitForAgentSmoke("Claude to show the entered line", in: claude) {
            agentSmokeTranscript(claude).contains(text)
        }
        try type(.enter, in: claude.prism)
    }
}
