import AppKit
import Carbon.HIToolbox
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(
        .enabled(
            if: ProcessInfo.processInfo.environment["MOON_RABBIT_OPENCODE_SMOKE_LAUNCHER"] != nil))
    func realOpenCodeQuestionLifecycleInZsh() async throws {
        let environment = ProcessInfo.processInfo.environment
        let launcher = try #require(environment["MOON_RABBIT_OPENCODE_SMOKE_LAUNCHER"])
        let directory = try #require(environment["MOON_RABBIT_OPENCODE_SMOKE_DIRECTORY"])
        let app = makeAgentSmokeApp(in: directory)
        defer { app.close() }
        let other = try #require(app.delegate.controllers.first?.window)
        let openCode = try await openProgramBadgeTestTab(from: other, in: app)
        let window = try #require(openCode.window)

        try await launchOpenCode(launcher, in: openCode)
        try await requestOpenCodeQuestion(
            in: openCode, switchingTo: other, directory: directory, app: app)
        let badge = try await awaitVisibleBadge("Needs Input", on: window, shownIn: other)
        #expect(other.tab.accessoryView == nil)
        try await answerOpenCodeQuestion(in: openCode, from: other, app: app)
        try await awaitBadgeRemoval(badge, from: window)
        try await exitOpenCode(in: openCode, app: app)
    }

    private func launchOpenCode(_ launcher: String, in controller: TerminalWindowController)
        async throws
    {
        controller.terminal.send(txt: agentSmokeShellCommand(launcher) + "\r")
        try await waitForAgentSmoke(
            "OpenCode to show its fixture model and report idle", in: controller
        ) {
            openCodeRootStatus(in: controller) == .idle
                && agentSmokeTranscript(controller).contains("Moon Rabbit fixture")
        }
    }

    private func requestOpenCodeQuestion(
        in controller: TerminalWindowController, switchingTo other: NSWindow, directory: String,
        app: AppFixture
    ) async throws {
        let prompt = "Ask the fixture color question."
        controller.terminal.send(txt: "\u{1B}[200~" + prompt + "\u{1B}[201~")
        try await waitForAgentSmoke("OpenCode to show the prompt", in: controller) {
            agentSmokeTranscript(controller).contains(prompt)
        }
        try app.type("\r", keyCode: UInt16(kVK_Return), in: controller.terminal)
        try await app.selectOtherNativeTab(other)
        try await waitForAgentSmoke("the background turn to start", in: controller) {
            openCodeRootStatus(in: controller) == .working
        }
        try #require(!controller.needsInput)
        // Release the response only after the other native tab has become selected.
        let gate = URL(fileURLWithPath: directory).appending(path: "release-question")
        try Data().write(to: gate, options: .atomic)
        try await waitForAgentSmoke("OpenCode to render its background question", in: controller) {
            openCodeRootStatus(in: controller) == .blocked
                && agentSmokeTranscript(controller).contains("Which fixture color should we use?")
                && agentSmokeTranscript(controller).contains("Indigo")
        }
    }

    private func answerOpenCodeQuestion(
        in controller: TerminalWindowController, from other: NSWindow, app: AppFixture
    ) async throws {
        let window = try #require(controller.window)
        try app.press("U", keyCode: UInt16(kVK_ANSI_U), in: other, modifiers: [.command, .shift])
        try await waitFor("the shortcut to focus OpenCode’s terminal") {
            other.tabGroup?.selectedWindow === window
                && window.firstResponder === controller.terminal
        }
        try app.type("\r", keyCode: UInt16(kVK_Return), in: controller.terminal)
        try await waitForAgentSmoke(
            "OpenCode to show the accepted answer and return to idle", in: controller
        ) {
            openCodeRootStatus(in: controller) == .idle && !controller.needsInput
                && agentSmokeTranscript(controller).contains("Moon Rabbit fixture accepted Indigo.")
        }
    }

    private func exitOpenCode(in controller: TerminalWindowController, app: AppFixture) async throws
    {
        try app.type(
            "\u{04}", keyCode: UInt16(kVK_ANSI_D), in: controller.terminal, modifiers: .control)
        try await waitForAgentSmoke(
            "the original zsh to resume after OpenCode exits", in: controller
        ) {
            agentSmokeTranscript(controller).contains("Agent shell returned: 0")
                && controller.terminal.sessionStatuses.isEmpty
                && controller.window?.tab.accessoryView == nil
        }
        controller.terminal.send(txt: #"printf '%s-%s\n' 'shell' 'responsive'"# + "\r")
        try await waitForAgentSmoke("zsh to execute another command", in: controller) {
            agentSmokeTranscript(controller).contains("shell-responsive")
        }
    }

    private func openCodeRootStatus(in controller: TerminalWindowController) -> ProgramStatus.State?
    {
        controller.terminal.sessionStatuses.first { $0.id.isEmpty && $0.app == "opencode" }?.state
    }
}
