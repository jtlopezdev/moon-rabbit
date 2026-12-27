// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MOON_RABBIT_CODEX_PROJECT"] != nil))
    func realCodexProjectWorkflowInLoginZsh() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["MOON_RABBIT_CODEX_PROJECT"])
        let project = CodexProject(directory: URL(filePath: path, directoryHint: .isDirectory))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        try #require(board.setString("\nAsk the fixture question.\nCafé 🐇", forType: .string))
        let changes = board.changeCount
        let app = project.open(using: board)
        defer { app.close() }
        let workflow = try await CodexWindow(app: app, project: project)
        let shared = try await workflow.startPlan()
        try await shared.insert(in: workflow.controller)
        try #require(board.changeCount == changes)
        try #require(try project.events.isEmpty)
        try pasteThroughMenu(in: workflow.window, app: app)
        try await workflow.submitPrompt()
        let runs = try await shared.rerun()

        let draft = try await workflow.prepareSibling(for: shared)
        try await workflow.checkAnswer(to: shared, runs: runs, whileEditing: draft)
        #expect(board.changeCount == changes)
        try await workflow.resumeLoginShell()
        try await workflow.finishDraft(draft, runs: runs)
    }
}

extension CodexWindow {
    fileprivate func prepareSibling(for shared: AgentSharedSelection) async throws -> SiblingDraft {
        if ProcessInfo.processInfo.environment["MOON_RABBIT_LIVE_RERUN"] == "1" {
            try #require(window.makeFirstResponder(shared.human))
            return SiblingDraft(pane: shared.human, recording: nil)
        }
        // Close the original source while the answer is pending. The CLI is
        // now the left pane and must check a citation beside a new live job.
        try shared.closeSource()
        return try await splitAndTypeDraft()
    }

    fileprivate func checkAnswer(
        to shared: AgentSharedSelection, runs: SharingRerun, whileEditing draft: SiblingDraft
    ) async throws {
        try await receiveQuestion(whileEditing: draft, runs: runs)
        try await chooseStop(whileEditing: draft)
        // Inspect the first answer before another turn moves its link offscreen.
        if ProcessInfo.processInfo.environment["MOON_RABBIT_KEEP_EVIDENCE"] == "1" {
            try await agent.compareCodexTranscript(in: app, project: project)
            try draft.check()
        }
        try await agent.verifyCodexScroll(in: controller)
        try draft.check()
        try await shared.checkReply(runs, finishSourceCommand: false)
        try draft.check()
    }
}

@MainActor
private struct CodexWindow {
    let app: AppFixture
    let project: CodexProject
    let controller: TerminalWindowController
    let window: NSWindow
    let agent: PrismTerminalView

    init(app: AppFixture, project: CodexProject) async throws {
        self.app = app
        self.project = project
        try #require(app.delegate.controllers.count == 1)
        controller = try #require(app.delegate.controllers.first)
        window = try #require(controller.window)
        try await project.verifyLogin(controller.prism)
        try AgentSharedSelection.split(controller, app: app)
        agent = controller.prism
    }

    func startPlan() async throws -> AgentSharedSelection {
        try await project.verifyLogin(agent)
        try #require(!agent.shows("project-scrollback"))
        try #require(agent.hasScrollbackMarker)
        try type("codex\r", in: agent)
        try await waitForAgentSmoke("Codex in the alternate buffer", in: controller) {
            agent.smokeSession.alternate == true
                && agent.sessionStatuses.contains { $0.app == "codex" && $0.state == .idle }
        }
        try type("/plan ", in: agent)
        try await waitFor("plan input") { agent.shows("/plan") }
        return try await AgentSharedSelection(
            app: app, agent: controller, question: "/Why did the cache retry?",
            writes: project.writes)
    }

    func submitPrompt() async throws {
        try await waitFor("both pasted lines") {
            agent.shows("Ask the fixture question.") && agent.shows("Café 🐇")
        }
        // A premature submission cannot include this separately typed final character.
        try type(".", in: agent)
        try await waitFor("the last character in the composer") { agent.shows("Café 🐇.") }
        try #require(try project.events.isEmpty)
        try type("\r", in: agent)
        try await waitForAgentSmoke("the first response event", in: controller) {
            (try? project.events) == ["prompt", "paused"]
        }
    }

    func splitAndTypeDraft() async throws -> SiblingDraft {
        try #require(try project.events == ["prompt", "paused"])
        try app.press("d", keyCode: 2, in: window)
        let right = controller.prism
        try await project.verifyLogin(right)
        try type("capture\r", in: right)
        try await waitFor("the sibling's input reader") { right.shows("draft>") }
        try type("echo rabbit", in: right)
        try await waitFor("the echoed draft") { right.shows("draft> echo rabbit") }
        try requireFocus(on: right, awayFrom: agent)
        return SiblingDraft(
            pane: right, recording: (right.projectRows, project.home.appending(path: "bytes")))
    }

    func receiveQuestion(whileEditing draft: SiblingDraft, runs: SharingRerun) async throws {
        try draft.check()
        try #require(try project.events == ["prompt", "paused"])
        try Data().write(to: project.root.appending(path: "release"))
        try await waitFor("the question in the inactive pane", timeout: .seconds(20)) {
            controller.needsInput && agent.shows("Continue the terminal test?")
                && agent.shows("› 1. Continue")
                && window.tab.accessoryView?.accessibilityLabel() == draft.waiting
        }
        try requireFocus(on: draft.pane, awayFrom: agent)
        try draft.check()
        #expect(agent.sessionStatuses.contains { $0.app == "codex" && $0.state == .blocked })
        #expect(draft.pane.sessionStatuses.isEmpty)
        #expect(window.subtitle == draft.waiting)
        if draft.recording == nil {
            try await runs.exposeQuestion(in: agent, writes: project.writes)
        } else {
            try await waitFor("the second option") { agent.shows("2. Stop") }
            try app.press(
                "U", keyCode: UInt16(kVK_ANSI_U), in: window, modifiers: [.command, .shift])
        }
        try requireFocus(on: agent, awayFrom: draft.pane)
        #expect(controller.needsInput)
    }

    func chooseStop(whileEditing draft: SiblingDraft) async throws {
        try app.type(
            "\u{f701}", keyCode: UInt16(kVK_DownArrow), in: agent,
            modifiers: [.function, .numericPad])
        try await waitFor("the non-default option") { agent.shows("› 2. Stop") }
        try #require(try project.events == ["prompt", "paused", "released"])
        try type("\r", in: agent)
        try await waitForAgentSmoke("Stop acknowledged", in: controller) {
            agent.shows("Fixture accepted Stop.") && !controller.needsInput
                && window.tab.accessoryView?.accessibilityLabel() == "Result Ready"
        }
        try draft.check()
    }

    func resumeLoginShell() async throws {
        try type("/exit", in: agent)
        try await waitFor("exit command") { agent.shows("/exit") }
        try type("\r", in: agent)
        try await waitForAgentSmoke("the original shell to resume", in: controller) {
            agent.smokeSession.alternate == false
                && agent.shellPrompt != nil && agent.sessionStatuses.isEmpty
        }
        // The status on the restored command line predates the CLI. Check the fresh prompt.
        try #require(agent.shellPrompt == "shell[0]>")
        #expect(agent.shows("shell[0]> codex"))
        #expect(agent.hasScrollbackMarker)
        #expect(!controller.needsInput)
        try type("echo rabbit\r", in: agent)
        try await waitFor("shell output distinct from command echo") {
            agent.projectRows.contains("rabbit")
        }
    }

    func finishDraft(_ draft: SiblingDraft, runs: SharingRerun) async throws {
        try draft.check()
        try requireFocus(on: agent, awayFrom: draft.pane)
        try app.pressFocusPaneShortcut(in: window)
        try requireFocus(on: draft.pane, awayFrom: agent)
        let expected = ["prompt", "paused", "released", "stop", "fact"]
        try #require(try project.events == expected)
        guard let recording = draft.recording else {
            return try await runs.finishCommand(in: draft.pane)
        }
        try type("z", in: draft.pane)
        try await waitFor("the sibling to consume all prior input") {
            draft.pane.shows("reader-done")
        }
        #expect(try Data(contentsOf: recording.capture) == Data("echo rabbitz".utf8))
        #expect(try project.events == expected)
    }

    private func requireFocus(
        on target: PrismTerminalView, awayFrom other: PrismTerminalView
    ) throws {
        try #require(controller.prism === target && window.firstResponder === target)
        try #require(window.accessibilityFocusedUIElement as? NSView === target)
        try #require(target.isAccessibilityFocused() && !other.isAccessibilityFocused())
    }

    private func type(_ text: String, in pane: PrismTerminalView) throws {
        let keys: [Character: Int] = [
            "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D,
            "e": kVK_ANSI_E, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "l": kVK_ANSI_L,
            "n": kVK_ANSI_N, "o": kVK_ANSI_O, "p": kVK_ANSI_P, "r": kVK_ANSI_R,
            "t": kVK_ANSI_T, "u": kVK_ANSI_U, "x": kVK_ANSI_X, "z": kVK_ANSI_Z,
            ".": kVK_ANSI_Period, "/": kVK_ANSI_Slash, " ": kVK_Space, "\r": kVK_Return,
        ]
        for character in text {
            let code = try #require(keys[character])
            try app.type(String(character), keyCode: UInt16(code), in: pane)
        }
    }
}
