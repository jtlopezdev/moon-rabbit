import AppKit
import Carbon.HIToolbox
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(
        .enabled(
            if: ProcessInfo.processInfo.environment["MOON_RABBIT_CODEX_SMOKE_LAUNCHER"] != nil))
    func realCodexQuestionLifecycleInZsh() async throws {
        let environment = ProcessInfo.processInfo.environment
        let launcher = try #require(environment["MOON_RABBIT_CODEX_SMOKE_LAUNCHER"])
        let directory = try #require(environment["MOON_RABBIT_CODEX_SMOKE_DIRECTORY"])
        let app = makeCodexSmokeApp(in: directory)
        defer { app.close() }
        let start = try #require(app.delegate.controllers.first?.window)
        try app.press("t", keyCode: UInt16(kVK_ANSI_T), in: start)
        try #require(app.delegate.controllers.count == 2)
        let codex = try #require(app.delegate.controllers.last)
        let codexWindow = try #require(codex.window)

        try await launchCodex(launcher, in: codex, switchingTo: start, app: app)
        try await submitDroppedImage(in: codex, directory: directory, app: app)
        try await verifyCompletedTurn(in: codex, whileViewing: start, app: app)
        try await submitCodexLine("/plan Ask the fixture question.", in: codex, app: app)
        start.tabGroup?.selectedWindow = start
        try await waitForQuestion("Continue the terminal test?", in: codex, window: codexWindow)
        try jumpToCodex(from: start, window: codexWindow, app: app)
        try await answerCodexQuestion(in: codex, window: codexWindow, app: app)
        try await cancelCodexQuestion(in: codex, window: codexWindow, app: app)
        try await exitCodex(in: codex, window: codexWindow, app: app)
    }

    private func makeCodexSmokeApp(in directory: String) -> AppFixture {
        let delegate = TerminalApplicationDelegate(
            launchPlan: ShellLaunchPlan(
                executable: "/bin/zsh", arguments: ["-f", "-i"], argumentZero: "zsh",
                directory: directory),
            defaults: AppFixture.isolatedDefaults()
        ) { SwiftTermSession(frame: $0) }
        // The smoke host sends input directly while its native tab selection models the user’s view.
        delegate.terminalAttention = TerminalAttentionEnvironment(
            isApplicationActive: { true },
            keyWindow: { [weak delegate] in
                let first = delegate?.controllers.first?.window
                return first?.tabGroup?.selectedWindow ?? first
            },
            requestDockAttention: {
                Issue.record("The active smoke fixture requested Dock attention")
            })
        let app = AppFixture(unlaunched: delegate)
        app.finishLaunching()
        return app
    }

    private func launchCodex(
        _ launcher: String, in codex: TerminalWindowController, switchingTo start: NSWindow,
        app: AppFixture
    ) async throws {
        let window = try #require(codex.window)
        let quotedLauncher = "'" + launcher.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let shellCommand = quotedLauncher + #"; printf 'Codex shell returned: %s\n' "$?""#
        codex.terminal.send(txt: shellCommand + "\r")
        try await app.selectOtherNativeTab(start)
        try await waitForCodex("real Codex CLI to start in the background", in: codex) {
            codexIsIdle(codex)
        }
        #expect(window.tab.accessoryView == nil)
        try await app.selectOtherNativeTab(window)
        #expect(window.tab.accessoryView == nil)
    }

    private func submitDroppedImage(
        in codex: TerminalWindowController, directory: String, app: AppFixture
    ) async throws {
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
        try #require(codex.terminal.performDragOperation(FileDropDraggingInfo(board)))
        try await waitForCodex("Codex to attach the dropped screenshot", in: codex) {
            codexTranscript(codex).contains("[Image #1]")
        }
        try await attachPromisedImage(data, in: codex)
        try await submitCodexLine("Inspect the dropped screenshot.", in: codex, app: app)
    }

    private func verifyCompletedTurn(
        in codex: TerminalWindowController, whileViewing start: NSWindow, app: AppFixture
    ) async throws {
        let window = try #require(codex.window)
        try await app.selectOtherNativeTab(start)
        try await waitForCodex("Codex to mark the completed screenshot turn", in: codex) {
            codexTranscript(codex).contains("Fixture received both screenshots.")
                && window.tab.accessoryView?.accessibilityLabel() == "Result Ready"
                && codex.terminal.sessionStatuses.contains {
                    $0.id.isEmpty && $0.app == "codex" && $0.state == .done
                }
        }
        try await app.selectOtherNativeTab(window)
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Result Ready")
        try app.type("x", keyCode: UInt16(kVK_ANSI_X), in: codex.terminal)
        try await waitForCodex("Codex to acknowledge completion on input", in: codex) {
            codexIsIdle(codex) && window.tab.accessoryView == nil
        }
        try app.type("\u{7F}", keyCode: UInt16(kVK_Delete), in: codex.terminal)
    }

    private func attachPromisedImage(_ data: Data, in codex: TerminalWindowController)
        async throws
    {
        let view = try #require(codex.terminal as? SystemAppearanceTerminalView)
        try #require(view.receivePromisedFiles([ScreenshotPromiseFixture(data: data)]))
        try await waitForCodex("Codex to attach the promised screenshot", in: codex) {
            codexTranscript(codex).contains("[Image #2]")
        }
    }

    private func submitCodexLine(
        _ text: String, in codex: TerminalWindowController, app: AppFixture
    ) async throws {
        codex.terminal.send(txt: text)
        try await waitForCodex("Codex to show the entered line", in: codex) {
            codexTranscript(codex).contains(text)
        }
        try app.type("\r", keyCode: UInt16(kVK_Return), in: codex.terminal)
    }

    private func waitForQuestion(
        _ question: String, in codex: TerminalWindowController, window: NSWindow
    ) async throws {
        try await waitForCodex("real Codex CLI to request an answer", in: codex) {
            let isWaiting = codex.terminal.sessionStatuses.contains {
                $0.app == "codex" && $0.state == .blocked
            }
            return isWaiting && window.tab.accessoryView?.accessibilityLabel() == "Needs Input"
                && codexTranscript(codex).contains(question)
        }
    }

    private func jumpToCodex(from start: NSWindow, window: NSWindow, app: AppFixture) throws {
        #expect(start.tab.accessoryView == nil)
        try app.press("U", keyCode: UInt16(kVK_ANSI_U), in: start, modifiers: [.command, .shift])
        #expect(start.tabGroup?.selectedWindow === window)
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Needs Input")
    }

    private func answerCodexQuestion(
        in codex: TerminalWindowController, window: NSWindow, app: AppFixture
    ) async throws {
        try app.type("\r", keyCode: UInt16(kVK_Return), in: codex.terminal)
        try await waitForCodex("the fixture model to acknowledge the selected answer", in: codex) {
            codexTranscript(codex).contains("Fixture accepted Continue.")
                && !codex.needsInput
                && window.tab.accessoryView?.accessibilityLabel() == "Result Ready"
        }
    }

    private func cancelCodexQuestion(
        in codex: TerminalWindowController, window: NSWindow, app: AppFixture
    ) async throws {
        try await submitCodexLine("Ask the cancellation question.", in: codex, app: app)
        try await waitForQuestion("Cancel the terminal test?", in: codex, window: window)
        try app.type("\u{1B}", keyCode: UInt16(kVK_Escape), in: codex.terminal)
        try await waitForCodex("Codex to recover from cancellation", in: codex) {
            codexTranscript(codex).contains("Conversation interrupted")
                && !codex.needsInput && window.tab.accessoryView == nil
        }
    }

    private func exitCodex(
        in codex: TerminalWindowController, window: NSWindow, app: AppFixture
    ) async throws {
        try await submitCodexLine("/exit", in: codex, app: app)
        try await waitForCodex("the original zsh to resume after Codex exits", in: codex) {
            codexTranscript(codex).contains("Codex shell returned: 0")
                && !codex.needsInput && window.tab.accessoryView == nil
        }
        codex.terminal.send(txt: #"printf '%s-%s\n' 'shell' 'responsive'"# + "\r")
        try await waitForCodex("zsh to execute another command", in: codex) {
            codexTranscript(codex).contains("shell-responsive")
        }
    }

    private func codexIsIdle(_ codex: TerminalWindowController) -> Bool {
        !codex.needsInput
            && codex.terminal.sessionStatuses.contains {
                $0.app == "codex" && $0.state == .idle
            }
    }

    private func codexTranscript(_ codex: TerminalWindowController) -> String {
        String(decoding: codex.terminal.getBufferAsData(), as: UTF8.self)
    }

    private func waitForCodex(
        _ description: String, in codex: TerminalWindowController, until condition: () -> Bool
    ) async throws {
        do {
            try await waitFor(description, timeout: .seconds(20)) {
                condition() || !codex.terminal.process.running
            }
            try #require(condition(), "Shell exited while waiting for \(description)")
        } catch {
            print("Program status records: \(codex.terminal.sessionStatuses)")
            print(
                "Native tab badge: \(codex.window?.tab.accessoryView?.accessibilityLabel() ?? "none")"
            )
            print(
                "PTY output while waiting for \(description):\n\(codexTranscript(codex).suffix(2_000))"
            )
            throw error
        }
    }
}
