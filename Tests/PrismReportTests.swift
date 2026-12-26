// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismKeepsReportsAcrossPageChangesAndResultsAcrossPrompts() async {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        session.launch(shellFixture("IFS= read -r line"))
        let reports = "\u{1b}]7501;state=done\u{7}\u{1b}]7501;state=blocked:id=build/test\u{7}"
        session.dataReceived(slice: Array(reports.utf8)[...])
        await drainTerminalCallbacks()
        let records = session.attention.statuses
        let episodes = session.attentionEpisodes
        #expect(records.map(\.state) == [.done, .blocked])
        for change in ["\u{1b}[3J", "\u{1b}[?1049h", "\u{1b}[?1049l"] {
            session.dataReceived(slice: Array(change.utf8)[...])
            await drainTerminalCallbacks()
            #expect(session.attention.statuses == records)
            #expect(session.attentionEpisodes == episodes)
        }
        session.dataReceived(slice: Array("\u{1b}]133;A\u{7}".utf8)[...])
        await drainTerminalCallbacks()
        #expect(session.attention.statuses.map(\.state) == [.done])
        #expect(session.attentionEpisodes[.resultReady] == episodes[.resultReady])
        #expect(session.attentionEpisodes[.needsInput] == nil)
        session.dataReceived(slice: Array("\u{1b}]7501;state=clear\u{7}".utf8)[...])
        await drainTerminalCallbacks()
        #expect(session.attention.statuses.isEmpty)
    }

    private var resetProbe: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty -echo || exit 1
            printf '\033]7501;state=done\007\033]7501;state=blocked:id=build/test\007'
            IFS= read -r line || exit 2
            printf '\033creset'
            IFS= read -r line || exit 3
            printf '\033]7501;state=working\007'
            IFS= read -r line
            """#)
    }

    @Test
    func prismResetClearsBothReportsAndTheBadgeBeforeMoreOutput() async throws {
        let app = AppFixture(resetProbe, makeSession: { PrismSession(frame: $0) })
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let session = try #require(controller.activePane.session as? PrismSession)
        try await waitFor("blocked child above the completed result") {
            window.tab.accessoryView?.accessibilityLabel() == "Needs Input"
        }
        #expect(session.attention.statuses.map(\.id) == ["", "build/test"])
        #expect(session.attention.statuses.map(\.state) == [.done, .blocked])
        let ready = try #require(session.attentionEpisodes[.resultReady])
        // Release the fixture without acknowledging the result as user input.
        try #require(session.writer.enqueue([13]) == true)
        #expect(session.attentionEpisodes[.resultReady] == ready)
        try await waitFor("post-reset marker") { session.terminal.string.contains("reset") }
        await drainTerminalCallbacks()
        #expect(session.isRunning)
        #expect(session.attention.statuses.isEmpty)
        #expect(session.attentionEpisodes.isEmpty)
        #expect(!controller.needsInput)
        #expect(window.tab.accessoryView == nil)
        try #require(session.writer.enqueue([13]) == true)
        try await waitFor("new root report") { session.attention.statuses.last?.state == .working }
        #expect(session.attention.statuses.map(\.id) == [""])
        #expect(window.tab.accessoryView == nil)
    }

    private var programProbe: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty -echo -icanon min 0 time 20 || exit 1
            expected=$(printf '\033]7501;?\033\\')
            printf '%s' "$expected"
            reply=$(/bin/dd bs=1 count="${#expected}" 2>/dev/null)
            [ "$reply" = "$expected" ] || exit 2
            printf '\033]7501;state=blocked:app=claude-code:kind=question\033\\'
            /bin/stty icanon
            IFS= read -r input
            printf '\033]133;A\007prompt'
            IFS= read -r input
            """#)
    }

    @Test
    func prismAnswersTheAgentAndClearsAttentionAtThePrompt() async throws {
        let app = AppFixture(programProbe, makeSession: { PrismSession(frame: $0) })
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let view = try #require(controller.terminalView as? PrismTerminalView)
        try await waitFor("child accepted the status probe reply") {
            controller.needsInput && window.tab.accessoryView != nil
        }
        try app.type("\r", keyCode: 36, in: view)
        try await waitFor("new prompt ends the active status") {
            view.string.contains("prompt") && !controller.needsInput
                && window.tab.accessoryView == nil
        }
    }
}
