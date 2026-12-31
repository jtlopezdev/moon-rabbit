// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKitTesting

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func pollingAnExitedJobPreservesTheNextJobsActionTitle() async throws {
        let fixture = try HostedPrism(plan: questionHandoff).scoped()
        let host = try fixture.host
        let terminal = fixture.terminal
        let session = terminal.session
        try await eventually(session.programStatuses.first?.state, equals: .blocked)
        let first = try #require(session.attentionEpisodes[.needsInput])
        let next = try advanceToActionTitle(terminal, host: host)
        try #require(session.programStatuses.first?.state == .blocked)
        try await waitFor("the poll to clear the first job") { session.programStatuses.isEmpty }
        try #require(session.attentionEpisodes.isEmpty)

        try host.pressKey(.return)
        try await eventually(session.programStatuses.first?.state, equals: .working)
        #expect(terminal.process.foregroundJob() == next)
        #expect(session.programStatuses.first?.needsInput == true)
        let second = try #require(session.attentionEpisodes[.needsInput])
        #expect(second != first)
        try host.checkIsolation()
    }

    private func advanceToActionTitle(_ terminal: PrismTerminalView, host: AppKitHost)
        throws -> TerminalForegroundJob
    {
        let previous = try #require(terminal.process.foregroundJob())
        try #require(!previous.isShell)
        try host.pressKey(.return)
        // Let the parser observe the next title before the main actor can poll for job exit.
        try whileHoldingMainActor("the second job's marker after its title") {
            terminal.parsedText.contains("title-parsed")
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
