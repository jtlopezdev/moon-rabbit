import AppKit
import Carbon.HIToolbox
import SwiftTerm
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
        let app = makeAgentSmokeApp(in: directory)
        defer { app.close() }
        let other = try #require(app.delegate.controllers.first?.window)
        let claude = try await openProgramBadgeTestTab(from: other, in: app)
        let window = try #require(claude.window)

        try await launchClaude(launcher, in: claude)
        try await requestClaudeQuestion(
            in: claude, switchingTo: other, directory: directory, app: app)
        let badge = try await awaitVisibleBadge("Needs Input", on: window, shownIn: other)
        try await openClaudeQuestionFromPicker(in: app, from: other, target: claude)
        try await answerClaudeQuestion(in: claude, app: app)
        try await exitClaude(in: claude, app: app)
        #expect(badge.window == nil)
    }

    private func openClaudeQuestionFromPicker(
        in app: AppFixture, from other: NSWindow, target: TerminalWindowController
    ) async throws {
        let clock = ContinuousClock()
        let start = clock.now
        let picker = try await PanePickerControls.open(in: app, from: other)
        defer { picker.dismiss() }
        let row = try picker.selectedText()
        let hasQuestion = row.contains { $0.contains("Choose a fixture color.") }
        print(
            "Claude question in pane picker: \(hasQuestion ? 1 : 0)/1 (\(start.duration(to: clock.now)))"
        )
        #expect(row.contains("Needs Input"))
        #expect(hasQuestion, "A real CLI's question should be readable before visiting its tab.")
        #expect(other.tabGroup?.selectedWindow === other)
        try picker.enter(in: app)
        let window = try #require(target.window)
        try await waitFor("Return in the picker to focus Claude’s terminal") {
            other.tabGroup?.selectedWindow === window && window.firstResponder === target.terminal
        }
    }

    private func launchClaude(_ launcher: String, in claude: TerminalWindowController) async throws
    {
        let command = agentSmokeShellCommand(launcher)
        claude.terminal.send(txt: command + "\r")
        try await waitForAgentSmoke("Claude to negotiate program status", in: claude) {
            claude.terminal.sessionStatuses.contains {
                $0.app == "claude-code" && $0.state == .idle
            }
                && agentSmokeTranscript(claude).contains("Claude Code")
        }
        #expect(claude.window?.tab.accessoryView == nil)
    }

    private func requestClaudeQuestion(
        in claude: TerminalWindowController, switchingTo other: NSWindow, directory: String,
        app: AppFixture
    ) async throws {
        try await submitClaudeLine("Please ask the fixture color question.", in: claude, app: app)
        try await app.selectOtherNativeTab(other)
        try #require(!claude.needsInput)
        // Release the response only after the other native tab has become selected.
        let gate = URL(fileURLWithPath: directory).appending(path: "release-question")
        try Data().write(to: gate, options: .atomic)
        try await waitForAgentSmoke(
            "Claude to display its question in the background tab", in: claude
        ) {
            claude.terminal.sessionStatuses.contains {
                $0.app == "claude-code" && $0.state == .blocked
            } && agentSmokeTranscript(claude).contains("Choose a fixture color.")
                && agentSmokeTranscript(claude).contains("Enter to select")
        }
    }

    private func answerClaudeQuestion(
        in claude: TerminalWindowController, app: AppFixture
    ) async throws {
        let window = try #require(claude.window)
        // Claude Code 2.1.337 briefly ignores keys after rendering the question.
        try await Task.sleep(for: .seconds(1))
        try app.type("\r", keyCode: UInt16(kVK_Return), in: claude.terminal)
        try await waitForAgentSmoke("Claude to acknowledge the selected answer", in: claude) {
            !claude.needsInput
                && agentSmokeTranscript(claude).contains("Claude fixture accepted Blue.")
                && claude.terminal.sessionStatuses.contains {
                    $0.app == "claude-code" && $0.state == .done
                }
        }
        _ = try await awaitVisibleBadge("Result Ready", on: window, shownIn: window)
    }

    private func exitClaude(in claude: TerminalWindowController, app: AppFixture) async throws {
        try await submitClaudeLine("/exit", in: claude, app: app)
        try await waitForAgentSmoke("the original zsh to resume after Claude exits", in: claude) {
            agentSmokeTranscript(claude).contains("Agent shell returned: 0")
                && claude.terminal.sessionStatuses.isEmpty
                && claude.window?.tab.accessoryView == nil
        }
        claude.terminal.send(txt: #"printf '%s-%s\n' 'shell' 'responsive'"# + "\r")
        try await waitForAgentSmoke("zsh to execute another command", in: claude) {
            agentSmokeTranscript(claude).contains("shell-responsive")
        }
    }

    private func submitClaudeLine(
        _ text: String, in claude: TerminalWindowController, app: AppFixture
    ) async throws {
        claude.terminal.send(txt: text)
        try await waitForAgentSmoke("Claude to show the entered line", in: claude) {
            agentSmokeTranscript(claude).contains(text)
        }
        try app.type("\r", keyCode: UInt16(kVK_Return), in: claude.terminal)
    }
}
