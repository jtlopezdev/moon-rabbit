import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func agentWaitKeepsTheFirstMatchAcrossRedrawAndShellExit() async throws {
        let plan = shellFixture("printf 'ready'; IFS= read -r line && printf 'finished'")
        let app = try HostedCommandWindow(plan)
        defer { app.close() }
        let controller = app.controller
        let marker = "[Image #1]"
        try await waitFor("the live shell") {
            agentSmokeTranscript(controller).contains("ready")
        }
        var reads = 0
        try await waitForAgentSmoke("the dropped screenshot", in: controller) {
            reads += 1
            let matched = agentSmokeTranscript(controller).contains(marker)
            // Draw after the first miss, then erase after the first match.
            controller.terminal.feed(text: matched ? "\u{1B}[2K" : marker)
            return matched
        }
        #expect(reads == 2)
        #expect(controller.terminal.process.running)
        #expect(!agentSmokeTranscript(controller).contains(marker))
        controller.terminal.send(txt: "\n")
        try await checkFinalOutput(in: controller)
    }

    private func checkFinalOutput(in controller: TerminalWindowController) async throws {
        try await waitFor("the child to exit") { !controller.terminal.process.running }
        try await waitForAgentSmoke("the last line", in: controller) {
            agentSmokeTranscript(controller).contains("finished")
        }

        var reads = 0
        await #expect(throws: WaitFailure.shellExited("a missing line")) {
            try await waitForAgentSmoke("a missing line", in: controller) {
                reads += 1
                return false
            }
        }
        #expect(reads == 1)
    }
}
