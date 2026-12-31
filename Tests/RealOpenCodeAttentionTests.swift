import Carbon.HIToolbox

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(
        .enabled(
            if: ProcessInfo.processInfo.environment["MOON_RABBIT_OPENCODE_SMOKE_LAUNCHER"] != nil))
    func realOpenCodeQuestionLifecycleInZsh() async throws {
        let environment = ProcessInfo.processInfo.environment
        let launcher = try #require(environment["MOON_RABBIT_OPENCODE_SMOKE_LAUNCHER"])
        let directory = try #require(environment["MOON_RABBIT_OPENCODE_SMOKE_DIRECTORY"])
        let app = makeAgentSmokeApp(in: directory).scoped()
        let other = try #require(app.delegate.controllers.first?.window)
        let openCode = try await openProgramBadgeTestTab(from: other, in: app)
        let window = try #require(openCode.window)

        try await launchOpenCode(launcher, in: openCode)
        try await app.requestOpenCodeQuestion(
            in: openCode, switchingTo: other, directory: directory)
        let badge = try await window.awaitVisibleBadge("Needs Input", shownIn: other)
        #expect(other.tab.accessoryView == nil)
        try await app.answerOpenCodeQuestion(in: openCode, from: other)
        try await window.awaitBadgeRemoval(badge)
        try await app.exitOpenCode(in: openCode)
    }

    private func launchOpenCode(_ launcher: String, in controller: TerminalWindowController)
        async throws
    {
        controller.prism.sendText(agentSmokeShellCommand(launcher) + "\r")
        try await waitForAgentSmoke(
            "OpenCode to show its fixture model and report idle", in: controller
        ) {
            controller.openCodeRootStatus() == .idle
                && agentSmokeTranscript(controller).contains("Moon Rabbit fixture")
        }
    }
}

extension AppFixture {
    fileprivate func requestOpenCodeQuestion(
        in controller: TerminalWindowController, switchingTo other: NSWindow, directory: String
    ) async throws {
        let prompt = "Ask the fixture color question."
        controller.prism.sendText("\u{1B}[200~" + prompt + "\u{1B}[201~")
        try await waitForAgentSmoke("OpenCode to show the prompt", in: controller) {
            agentSmokeTranscript(controller).contains(prompt)
        }
        try type(.enter, in: controller.prism)
        try await selectOtherNativeTab(other)
        try await waitForAgentSmoke("the background turn to start", in: controller) {
            controller.openCodeRootStatus() == .working
        }
        try #require(!controller.needsInput)
        // Release the response only after the other native tab has become selected.
        let gate = URL(fileURLWithPath: directory).appending(path: "release-question")
        try Data().write(to: gate, options: .atomic)
        try await waitForAgentSmoke("OpenCode to render its background question", in: controller) {
            controller.openCodeRootStatus() == .blocked
                && agentSmokeTranscript(controller).contains("Which fixture color should we use?")
                && agentSmokeTranscript(controller).contains("Indigo")
        }
    }

    fileprivate func answerOpenCodeQuestion(
        in controller: TerminalWindowController, from other: NSWindow
    ) async throws {
        let window = try #require(controller.window)
        try press(.jumpToAgent, in: other)
        try await eventually(
            other.tabGroup?.selectedWindow === window && window.firstResponder === controller.prism)
        try type(.enter, in: controller.prism)
        try await waitForAgentSmoke(
            "OpenCode to show the accepted answer and return to idle", in: controller
        ) {
            controller.openCodeRootStatus() == .idle && !controller.needsInput
                && agentSmokeTranscript(controller).contains("Moon Rabbit fixture accepted Indigo.")
        }
    }

    fileprivate func exitOpenCode(in controller: TerminalWindowController) async throws {
        try type(
            "\u{04}", keyCode: UInt16(kVK_ANSI_D), in: controller.prism, modifiers: .control)
        try await waitForAgentSmoke(
            "the original zsh to resume after OpenCode exits", in: controller
        ) {
            agentSmokeTranscript(controller).contains("Agent shell returned: 0")
                && controller.prism.sessionStatuses.isEmpty
                && controller.window?.tab.accessoryView == nil
        }
        controller.prism.sendText(#"printf '%s-%s\n' 'shell' 'responsive'"# + "\r")
        try await waitForAgentSmoke("zsh to execute another command", in: controller) {
            agentSmokeTranscript(controller).contains("shell-responsive")
        }
    }
}

extension TerminalWindowController {
    fileprivate func openCodeRootStatus() -> ProgramStatus.State? {
        prism.sessionStatuses.first { $0.id.isEmpty && $0.app == "opencode" }?.state
    }
}
