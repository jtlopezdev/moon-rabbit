// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Darwin
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func closeStopsDirectoryReportsAndStillDeliversTheChildExit() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        let terminal = try #require(session.view as? LocalProcessTerminalView)
        var directoryReports = 0
        var childExits = 0
        session.onEvent = { event in
            if case .directoryReported = event { directoryReports += 1 }
            if case .exited = event { childExits += 1 }
        }
        let script = #"printf '\033]7;file:///private/tmp\007'; IFS= read -r line"#
        session.launch(shellFixture(script))
        try await waitFor("the child's first directory report") { directoryReports == 1 }

        session.close()
        terminal.hostCurrentDirectoryUpdate(source: terminal, directory: "file:///private/etc")
        try await waitFor("the closed child's exit") { childExits == 1 }
        #expect(directoryReports == 1)
    }

    @Test
    func closeStopsLaunchFailureCallbacks() throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        let terminal = try #require(session.view as? LocalProcessTerminalView)
        let delegate = try #require(terminal.processDelegate)
        var failures = 0
        session.onEvent = { event in
            if case .launchFailed = event { failures += 1 }
        }

        delegate.processFailedToStart(source: terminal, error: .forkFailed(EAGAIN))
        #expect(failures == 1)
        session.close()
        delegate.processFailedToStart(source: terminal, error: .forkFailed(EAGAIN))
        #expect(failures == 1)
    }

    @Test
    func closeImmediatelyHidesBothAttentionEpisodes() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        let terminal = try #require(session.view as? LocalProcessTerminalView)
        session.launch(ProgramBadgeFixture.shell)
        terminal.send(txt: "done-with-blocked-child\n")
        try await waitFor("the child's two attention episodes") {
            session.attentionEpisodes.count == 2
        }

        session.close()
        #expect(session.attentionEpisodes.isEmpty)
        await drainTerminalCallbacks()
        #expect(session.attentionEpisodes.isEmpty)
    }

    @Test
    func releasingProgramAttentionCancelsItsPendingPoll() async throws {
        let terminal = LocalProcessTerminalView(frame: TerminalWindow.defaultContentRect)
        defer { terminal.updateUiClosed() }
        var enteredWait = false
        var cancelledWait = false
        var attention: TerminalProgramAttention? = TerminalProgramAttention(
            terminal: terminal,
            wait: {
                enteredWait = true
                defer { cancelledWait = Task.isCancelled }
                try await Task.sleep(for: .seconds(30))
            },
            foregroundJob: { TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 11) })
        terminal.setHostEventReceiver(try #require(attention?.receiver))
        terminal.feed(text: "\u{1b}]7501;state=blocked\u{7}")
        try #require(attention?.attentionEpisodes[.needsInput] != nil)
        attention?.watch()
        try await waitFor("the program attention poll to begin") { enteredWait }

        attention = nil
        try await waitFor("the discarded program attention poll to be cancelled") { cancelledWait }
    }
}
