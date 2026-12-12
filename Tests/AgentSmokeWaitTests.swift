import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func agentWaitKeepsTheFirstMatchAcrossARedraw() async throws {
        let app = AppFixture(shellFixture("printf 'ready'; IFS= read -r line"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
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
    }

    @Test
    func agentWaitChecksFinalOutputBeforeReportingShellExit() async throws {
        let app = AppFixture(shellFixture("printf 'finished'"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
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
