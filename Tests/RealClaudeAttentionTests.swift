import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(
        .enabled(
            if: ProcessInfo.processInfo.environment["MOON_RABBIT_CLAUDE_SMOKE_LAUNCHER"] != nil))
    func realClaudeQuestionLifecycleInZsh() async throws {
        let environment = ProcessInfo.processInfo.environment
        let launcher = try #require(environment["MOON_RABBIT_CLAUDE_SMOKE_LAUNCHER"])
        let directory = try #require(environment["MOON_RABBIT_CLAUDE_SMOKE_DIRECTORY"])
        let board = NSPasteboard.withUniqueName()
        let changes = board.changeCount
        let app = makeAgentSmokeApp(in: directory, pasteboard: board)
        defer {
            for reader in app.delegate.readers.windows { reader.close() }
            app.close()
            board.releaseGlobally()
        }
        let other = try #require(app.delegate.controllers.first?.window)
        let claude = try await openProgramBadgeTestTab(from: other, in: app)
        let window = try #require(claude.window)

        let shared = try await launchClaude(launcher, in: claude, app: app)
        // Claude collapses a seven-line paste. The fixture validates its expanded contents.
        try await shared.insert(in: claude, collapsedPreview: "[Pasted text #1 +6 lines]")
        try #require(board.changeCount == changes)
        try await requestClaudeQuestion(
            in: claude, switchingTo: other, directory: directory, app: app)
        let badge = try await awaitVisibleBadge("Needs Input", on: window, shownIn: other)
        try await answerClaudeQuestion(in: claude, from: other, app: app)
        try await shared.reveal()
        #expect(board.changeCount == changes)
        try await exitClaude(in: claude, app: app)
        #expect(badge.window == nil)
    }

    private func launchClaude(
        _ launcher: String, in claude: TerminalWindowController, app: AppFixture
    ) async throws -> AgentSharedSelection {
        let source = #"printf 'private-sentinel\ncache miss\nretry later\nprivate-sentinel\n'"#
        claude.prism.sendText(source + "\r")
        try await waitForAgentSmoke("the shell output to share", in: claude) {
            claude.prism.string.contains(
                "private-sentinel\ncache miss\nretry later\nprivate-sentinel")
        }
        let shared = try AgentSharedSelection(
            app: app, pane: claude.prism, question: "Please ask the fixture color question.")
        let command = #"printf '\033[2J\033[H'; "# + agentSmokeShellCommand(launcher)
        claude.prism.sendText(command + "\r")
        try await waitForAgentSmoke("Claude to negotiate program status", in: claude) {
            claude.prism.sessionStatuses.contains {
                $0.app == "claude-code" && $0.state == .idle
            }
                && agentSmokeTranscript(claude).contains("Claude Code")
        }
        #expect(claude.window?.tab.accessoryView == nil)
        return shared
    }

    private func requestClaudeQuestion(
        in claude: TerminalWindowController, switchingTo other: NSWindow, directory: String,
        app: AppFixture
    ) async throws {
        let workspace = URL(fileURLWithPath: directory)
        let received = workspace.appending(path: "received-question")
        try #require(!FileManager.default.fileExists(atPath: received.path))
        try #require(
            claude.prism.sessionStatuses.contains {
                $0.app == "claude-code" && $0.state == .idle
            })
        try app.type("\r", keyCode: UInt16(kVK_Return), in: claude.prism)
        try await app.selectOtherNativeTab(other)
        try await waitForAgentSmoke("the submitted Claude prompt", in: claude) {
            FileManager.default.fileExists(atPath: received.path)
        }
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
    }

    private func answerClaudeQuestion(
        in claude: TerminalWindowController, from other: NSWindow, app: AppFixture
    ) async throws {
        let window = try #require(claude.window)
        try app.press("U", keyCode: UInt16(kVK_ANSI_U), in: other, modifiers: [.command, .shift])
        try await waitFor("the shortcut to focus Claude’s terminal") {
            other.tabGroup?.selectedWindow === window && window.firstResponder === claude.prism
        }
        // Claude Code 2.1.337 briefly ignores keys after rendering the question.
        try await Task.sleep(for: .seconds(1))
        try app.type("\r", keyCode: UInt16(kVK_Return), in: claude.prism)
        try await waitForAgentSmoke("Claude to acknowledge the selected answer", in: claude) {
            !claude.needsInput
                && agentSmokeTranscript(claude).contains("Claude fixture accepted Blue.")
                && claude.prism.sessionStatuses.contains {
                    $0.app == "claude-code" && $0.state == .done
                }
        }
        _ = try await awaitVisibleBadge("Result Ready", on: window, shownIn: window)
    }

    private func exitClaude(in claude: TerminalWindowController, app: AppFixture) async throws {
        try await submitClaudeLine("/exit", in: claude, app: app)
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

    private func submitClaudeLine(
        _ text: String, in claude: TerminalWindowController, app: AppFixture
    ) async throws {
        claude.prism.sendText(text)
        try await waitForAgentSmoke("Claude to show the entered line", in: claude) {
            agentSmokeTranscript(claude).contains(text)
        }
        try app.type("\r", keyCode: UInt16(kVK_Return), in: claude.prism)
    }
}
