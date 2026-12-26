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

        // Remove the original source while the response is pending. The agent
        // is now the left pane of the next split. Its citation must still work.
        try shared.closeSource()
        let draft = try await workflow.splitAndTypeDraft()
        try await workflow.checkAnswer(to: shared, runs: runs, whileEditing: draft)
        #expect(board.changeCount == changes)
        try await workflow.resumeLoginShell()
        try await workflow.finishDraft(draft)
    }
}

extension CodexWindow {
    fileprivate func checkAnswer(
        to shared: AgentSharedSelection, runs: SharingRerun, whileEditing draft: SiblingDraft
    ) async throws {
        try await receiveQuestion(whileEditing: draft)
        try await chooseStop(whileEditing: draft)
        try await shared.checkReply(runs, withSource: false)
        try draft.check()
        if ProcessInfo.processInfo.environment["MOON_RABBIT_KEEP_EVIDENCE"] == "1" {
            try await left.compareCodexTranscript(in: app, project: project)
            try draft.check()
        }
        try await left.verifyCodexScroll(in: controller)
        try draft.check()
    }
}

@MainActor
private struct SiblingDraft {
    let pane: PrismTerminalView
    let screen: [String]
    let capture: URL

    func check() throws {
        #expect(pane.smokeSession.process.running)
        #expect(pane.projectRows == screen)
        #expect(try Data(contentsOf: capture) == Data("echo rabbit".utf8))
    }
}

@MainActor
private struct CodexWindow {
    let app: AppFixture
    let project: CodexProject
    let controller: TerminalWindowController
    let window: NSWindow
    let left: PrismTerminalView

    init(app: AppFixture, project: CodexProject) async throws {
        self.app = app
        self.project = project
        try #require(app.delegate.controllers.count == 1)
        controller = try #require(app.delegate.controllers.first)
        window = try #require(controller.window)
        try await project.verifyLogin(controller.prism)
        try AgentSharedSelection.split(controller, app: app)
        left = controller.prism
    }

    func startPlan() async throws -> AgentSharedSelection {
        try await project.verifyLogin(left)
        try #require(!left.shows("project-scrollback"))
        try #require(left.hasScrollbackMarker)
        try type("codex\r", in: left)
        try await waitForAgentSmoke("Codex in the alternate buffer", in: controller) {
            left.smokeSession.alternate == true
                && left.sessionStatuses.contains { $0.app == "codex" && $0.state == .idle }
        }
        try type("/plan ", in: left)
        try await waitFor("plan input") { left.shows("/plan") }
        return try await AgentSharedSelection(
            app: app, agent: controller, question: "/Why did the cache retry?",
            writes: project.writes)
    }

    func submitPrompt() async throws {
        try await waitFor("both pasted lines") {
            left.shows("Ask the fixture question.") && left.shows("Café 🐇")
        }
        // A premature submission cannot include this separately typed final character.
        try type(".", in: left)
        try await waitFor("the last character in the composer") { left.shows("Café 🐇.") }
        try #require(try project.events.isEmpty)
        try type("\r", in: left)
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
        try requireFocus(on: right, awayFrom: left)
        return SiblingDraft(
            pane: right, screen: right.projectRows, capture: project.home.appending(path: "bytes"))
    }

    func receiveQuestion(whileEditing draft: SiblingDraft) async throws {
        try draft.check()
        try #require(try project.events == ["prompt", "paused"])
        try Data().write(to: project.root.appending(path: "release"))
        try await waitFor("the question in the inactive pane", timeout: .seconds(20)) {
            controller.needsInput && left.shows("Continue the terminal test?")
                && left.shows("› 1. Continue") && left.shows("2. Stop")
                && window.tab.accessoryView?.accessibilityLabel() == "Needs Input · Left pane"
        }
        try requireFocus(on: draft.pane, awayFrom: left)
        try draft.check()
        #expect(left.sessionStatuses.contains { $0.app == "codex" && $0.state == .blocked })
        #expect(draft.pane.sessionStatuses.isEmpty)
        #expect(window.subtitle == "Needs Input · Left pane")
        try app.press("U", keyCode: UInt16(kVK_ANSI_U), in: window, modifiers: [.command, .shift])
        try requireFocus(on: left, awayFrom: draft.pane)
        #expect(controller.needsInput)
    }

    func chooseStop(whileEditing draft: SiblingDraft) async throws {
        try app.type(
            "\u{f701}", keyCode: UInt16(kVK_DownArrow), in: left,
            modifiers: [.function, .numericPad])
        try await waitFor("the non-default option") { left.shows("› 2. Stop") }
        try #require(try project.events == ["prompt", "paused", "released"])
        try type("\r", in: left)
        try await waitForAgentSmoke("Stop acknowledged", in: controller) {
            left.shows("Fixture accepted Stop.") && !controller.needsInput
                && window.tab.accessoryView?.accessibilityLabel() == "Result Ready"
        }
        try draft.check()
    }

    func resumeLoginShell() async throws {
        try type("/exit", in: left)
        try await waitFor("exit command") { left.shows("/exit") }
        try type("\r", in: left)
        try await waitForAgentSmoke("the original shell to resume", in: controller) {
            left.smokeSession.alternate == false
                && left.shellPrompt != nil && left.sessionStatuses.isEmpty
        }
        // The status on the restored command line predates the CLI. Check the fresh prompt.
        try #require(left.shellPrompt == "shell[0]>")
        #expect(left.shows("shell[0]> codex"))
        #expect(left.hasScrollbackMarker)
        #expect(!controller.needsInput)
        try type("echo rabbit\r", in: left)
        try await waitFor("shell output distinct from command echo") {
            left.projectRows.contains("rabbit")
        }
    }

    func finishDraft(_ draft: SiblingDraft) async throws {
        try draft.check()
        try requireFocus(on: left, awayFrom: draft.pane)
        try app.pressFocusPaneShortcut(in: window)
        try requireFocus(on: draft.pane, awayFrom: left)
        try type("z", in: draft.pane)
        try await waitFor("the sibling to consume all prior input") {
            draft.pane.shows("reader-done")
        }
        #expect(try Data(contentsOf: draft.capture) == Data("echo rabbitz".utf8))
        #expect(try project.events == ["prompt", "paused", "released", "stop"])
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

extension PrismTerminalView {
    fileprivate var projectRows: [String] { string.components(separatedBy: "\n") }

    var shellPrompt: String? {
        let row = projectRows.last { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let prompt = row?.trimmingCharacters(in: .whitespaces),
            prompt.hasPrefix("shell["), prompt.hasSuffix("]>")
        else { return nil }
        return prompt
    }

    fileprivate func shows(_ text: String) -> Bool {
        projectRows.contains { $0.contains(text) }
    }

    fileprivate var hasScrollbackMarker: Bool {
        String(decoding: smokeSession.scrollbackExportData(), as: UTF8.self).contains(
            "project-scrollback")
    }
}
