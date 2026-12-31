// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func agentWaitKeepsTheFirstMatchAcrossRedrawAndShellExit() async throws {
        let plan = shellFixture("printf 'ready'; IFS= read -r line && printf 'finished'")
        let app = try HostedCommandWindow(plan, makeSession: startupSession).scoped()
        let controller = app.controller
        let session = controller.prism.smokeSession
        let marker = "[Image #1]"
        try await expectOutput("ready", in: agentSmokeTranscript(controller))
        var reads = 0
        try await waitForAgentSmoke("the dropped screenshot", in: controller) {
            reads += 1
            let matched = agentSmokeTranscript(controller).contains(marker)
            // Publish the draw or erase before the predicate returns. A second
            // read in the same poll would observe the opposite result.
            session.receive(matched ? "\u{1B}[2K" : marker)
            session.render()
            return matched
        }
        #expect(reads == 2)
        #expect(session.isRunning)
        #expect(!agentSmokeTranscript(controller).contains(marker))
        try app.key(.return, in: session.terminal)
        try await checkFinalOutput(in: controller)
    }

    private func checkFinalOutput(in controller: TerminalWindowController) async throws {
        try await eventually(
            controller.prism.smokeSession.machine.phase, equals: .ended(.exited(0)))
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
