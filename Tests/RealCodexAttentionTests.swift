import Carbon.HIToolbox

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(
        .enabled(
            if: ProcessInfo.processInfo.environment["MOON_RABBIT_CODEX_SMOKE_LAUNCHER"] != nil))
    func realCodexQuestionLifecycleInZsh() async throws {
        let environment = ProcessInfo.processInfo.environment
        let launcher = try #require(environment["MOON_RABBIT_CODEX_SMOKE_LAUNCHER"])
        let directory = try #require(environment["MOON_RABBIT_CODEX_SMOKE_DIRECTORY"])
        let app = makeAgentSmokeApp(in: directory).scoped()
        let start = try #require(app.delegate.controllers.first?.window)
        let codex = try app.open(.newTab, in: start, expecting: 2)
        let codexWindow = try #require(codex.window)

        try await app.launchCodex(launcher, in: codex, switchingTo: start)
        try await app.submitDroppedImage(in: codex, directory: directory)
        try await app.verifyCompletedTurn(in: codex, whileViewing: start)
        try await app.submitCodexLine("/plan Ask the fixture question.", in: codex)
        start.tabGroup?.selectedWindow = start
        try await codex.waitForQuestion("Continue the terminal test?", window: codexWindow)
        try app.jumpToCodex(from: start, window: codexWindow)
        try await app.answerCodexQuestion(in: codex, window: codexWindow)
        try await app.cancelCodexQuestion(in: codex, window: codexWindow)
        try await app.exitCodex(in: codex, window: codexWindow)
    }
}

extension AppFixture {
    fileprivate func launchCodex(
        _ launcher: String, in codex: TerminalWindowController, switchingTo start: NSWindow
    ) async throws {
        let window = try #require(codex.window)
        let shellCommand = agentSmokeShellCommand(launcher)
        codex.prism.sendText(shellCommand + "\r")
        try await selectOtherNativeTab(start)
        try await waitForAgentSmoke("real Codex CLI to start in the background", in: codex) {
            codex.codexIsIdle()
        }
        #expect(window.tab.accessoryView == nil)
        try await selectOtherNativeTab(window)
        #expect(window.tab.accessoryView == nil)
    }

    fileprivate func submitDroppedImage(in codex: TerminalWindowController, directory: String)
        async throws
    {
        let image = URL(fileURLWithPath: directory).appending(path: "It's a screenshot.png")
        let data = try #require(
            Data(
                base64Encoded:
                    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNICbgDAAKsAZGKVPqkAAAAAElFTkSuQmCC"
            ))
        try data.write(to: image)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        try #require(board.writeObjects([image as NSURL]))
        try #require(codex.prism.performDragOperation(FileDropDraggingInfo(board)))
        try await waitForAgentSmoke("Codex to attach the dropped screenshot", in: codex) {
            agentSmokeTranscript(codex).contains("[Image #1]")
        }
        try await codex.attachPromisedImage(data)
        try await submitCodexLine("Inspect the dropped screenshot.", in: codex)
    }

    fileprivate func verifyCompletedTurn(
        in codex: TerminalWindowController, whileViewing start: NSWindow
    ) async throws {
        let window = try #require(codex.window)
        try await selectOtherNativeTab(start)
        try await waitForAgentSmoke("Codex to mark the completed screenshot turn", in: codex) {
            agentSmokeTranscript(codex).contains("Fixture received both screenshots.")
                && window.tab.accessoryView?.accessibilityLabel() == "Result Ready"
                && codex.prism.sessionStatuses.contains {
                    $0.id.isEmpty && $0.app == "codex" && $0.state == .done
                }
        }
        try await selectOtherNativeTab(window)
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Result Ready")
        try type(.x, in: codex.prism)
        try await waitForAgentSmoke("Codex to acknowledge completion on input", in: codex) {
            codex.codexIsIdle() && window.tab.accessoryView == nil
        }
        try type("\u{7F}", keyCode: UInt16(kVK_Delete), in: codex.prism)
    }

    fileprivate func submitCodexLine(_ text: String, in codex: TerminalWindowController)
        async throws
    {
        codex.prism.smokeSession.paste(text)
        try await waitForAgentSmoke("Codex to show the entered line", in: codex) {
            agentSmokeTranscript(codex).contains(text)
        }
        try type(.enter, in: codex.prism)
    }

    fileprivate func jumpToCodex(from start: NSWindow, window: NSWindow) throws {
        #expect(start.tab.accessoryView == nil)
        try press(.jumpToAgent, in: start)
        #expect(start.tabGroup?.selectedWindow === window)
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Needs Input")
    }

    fileprivate func answerCodexQuestion(in codex: TerminalWindowController, window: NSWindow)
        async throws
    {
        try type(.enter, in: codex.prism)
        try await waitForAgentSmoke(
            "the fixture model to acknowledge the selected answer", in: codex
        ) {
            agentSmokeTranscript(codex).contains("Fixture accepted Continue.")
                && !codex.needsInput
                && window.tab.accessoryView?.accessibilityLabel() == "Result Ready"
        }
    }

    fileprivate func cancelCodexQuestion(in codex: TerminalWindowController, window: NSWindow)
        async throws
    {
        try await submitCodexLine("Ask the cancellation question.", in: codex)
        try await codex.waitForQuestion("Cancel the terminal test?", window: window)
        try type(.escape, in: codex.prism)
        try await waitForAgentSmoke("Codex to recover from cancellation", in: codex) {
            agentSmokeTranscript(codex).contains("Conversation interrupted")
                && !codex.needsInput && window.tab.accessoryView == nil
        }
    }

    fileprivate func exitCodex(in codex: TerminalWindowController, window: NSWindow) async throws {
        try await submitCodexLine("/exit", in: codex)
        try await waitForAgentSmoke("the original zsh to resume after Codex exits", in: codex) {
            agentSmokeTranscript(codex).contains("Agent shell returned: 0")
                && !codex.needsInput && window.tab.accessoryView == nil
        }
        codex.prism.sendText(#"printf '%s-%s\n' 'shell' 'responsive'"# + "\r")
        try await waitForAgentSmoke("zsh to execute another command", in: codex) {
            agentSmokeTranscript(codex).contains("shell-responsive")
        }
    }
}

extension TerminalWindowController {
    fileprivate func attachPromisedImage(_ data: Data) async throws {
        let view = prism
        let target = try #require(view.smokeSession.targets.snapshot())
        let item = TerminalDropItem.promise(ScreenshotPromiseFixture(data: data))
        try #require(view.receiveDrop([item], for: target))
        try await waitForAgentSmoke("Codex to attach the promised screenshot", in: self) {
            agentSmokeTranscript(self).contains("[Image #2]")
        }
    }

    fileprivate func waitForQuestion(_ question: String, window: NSWindow) async throws {
        try await waitForAgentSmoke("real Codex CLI to request an answer", in: self) {
            let isWaiting = prism.sessionStatuses.contains {
                $0.app == "codex" && $0.state == .blocked
            }
            return isWaiting && window.tab.accessoryView?.accessibilityLabel() == "Needs Input"
                && agentSmokeTranscript(self).contains(question)
        }
    }

    fileprivate func codexIsIdle() -> Bool {
        !needsInput
            && prism.sessionStatuses.contains {
                $0.app == "codex" && $0.state == .idle
            }
    }
}
