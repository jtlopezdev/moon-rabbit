// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKitTesting
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func pollingAnExitedJobPreservesTheNextJobsActionTitle() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        let terminal = try #require(session.view as? LocalProcessTerminalView)
        let host = try AppKitHost(terminal)
        defer { host.close() }
        defer { session.close() }
        try host.byRole(.textArea).exactlyOne().focus()
        session.launch(questionHandoff)
        try await waitFor("the first job to block") {
            session.programStatuses.first?.state == .blocked
        }
        let first = try #require(session.attentionEpisodes[.needsInput])
        let next = try advanceToActionTitle(terminal, host: host)
        try #require(session.programStatuses.first?.state == .blocked)
        try await waitFor("the poll to clear the first job") { session.programStatuses.isEmpty }
        try #require(session.attentionEpisodes.isEmpty)

        try host.pressKey(.return)
        try await waitFor("the next job's working report") {
            session.programStatuses.first?.state == .working
        }
        #expect(terminal.process.foregroundJob() == next)
        #expect(session.programStatuses.first?.needsInput == true)
        let second = try #require(session.attentionEpisodes[.needsInput])
        #expect(second != first)
        try host.checkIsolation()
    }

    private func advanceToActionTitle(_ terminal: LocalProcessTerminalView, host: AppKitHost)
        throws -> TerminalForegroundJob
    {
        let previous = try #require(terminal.process.foregroundJob())
        try #require(!previous.isShell)
        try host.pressKey(.return)
        // Let the parser observe the next title before the main actor can poll for job exit.
        try whileHoldingMainActor("the second job's marker after its title") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains("title-parsed")
        }
        let next = try #require(terminal.process.foregroundJob())
        try #require(!next.isShell && previous.group != next.group)
        return next
    }

    private var questionHandoff: ShellLaunchPlan {
        let script = #"""
            set -m
            /bin/sh -c 'printf "\033]7501;state=blocked\007"; IFS= read -r finish'
            /bin/sh -c '
                printf "\033]0;[ ! ] Action Required\007title-parsed\n"
                IFS= read -r start || exit 1
                printf "\033]7501;app=codex:state=working\007"
                IFS= read -r finish'
            exit $?
            """#
        return ShellLaunchPlan(
            executable: "/bin/bash", arguments: ["-c", script], argumentZero: "bash",
            directory: "/private/tmp")
    }
}
