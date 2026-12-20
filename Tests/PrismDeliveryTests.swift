// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import SwiftTerm
    import Testing

    @testable import MoonRabbit

    extension TerminalWindowTests {
        @Test
        func prismKeepsTheForegroundGroupAtOutputReceipt() async throws {
            let session = PrismSession(frame: TerminalWindow.defaultContentRect)
            defer { session.close() }
            let script = #"""
                set -m
                /bin/sh -c 'printf first; IFS= read -r command'
                /bin/sh -c 'printf second; IFS= read -r command'
                exit 0
                """#
            session.launch(
                ShellLaunchPlan(
                    executable: "/bin/bash", arguments: ["-c", script], argumentZero: "bash",
                    directory: "/private/tmp"))
            try await waitFor("first foreground job") { session.terminal.string.contains("first") }
            let first = try #require(session.process.foregroundJob())
            try #require(!first.isShell)
            session.dataReceived(slice: Array("\u{1b}]0;[ ! ] Action Required\u{7}".utf8)[...])
            session.send(Array("finish\n".utf8))
            try whileHoldingMainActor("next foreground group") {
                guard let next = session.process.foregroundJob() else { return false }
                return !next.isShell && next != first
            }
            let working = "\u{1b}]7501;state=working:app=codex\u{7}"
            session.dataReceived(slice: Array(working.utf8)[...])
            await drainTerminalCallbacks()
            #expect(session.attentionEpisodes[.needsInput] == nil)
        }

        private var burst: ShellLaunchPlan {
            shellFixture(
                #"""
                /bin/stty -echo
                printf 'A\033]0;ready\007'
                IFS= read -r key && [ "$key" = x ] || exit 2
                for c in B C D E F G H I J K L M N O P Q R S T U V W X Y Z; do
                    printf %s "$c" || exit 3
                    /bin/sleep 0.015
                done
                exit 7
                """#)
        }

        @Test
        func prismDrainsWhileTheWindowIsBusy() async throws {
            let session = PrismSession(frame: TerminalWindow.defaultContentRect)
            defer { session.close() }
            var exits = [Int32?]()
            session.onEvent = { [weak session] event in
                if case .titleChanged("ready") = event {
                    session?.send([120, 13])
                    // Hold the UI until the transport completes or times out.
                    let deadline = ContinuousClock.now + .seconds(4)
                    while session?.isRunning == true && ContinuousClock.now < deadline {
                        Thread.sleep(forTimeInterval: 0.01)
                    }
                    #expect(session?.isRunning == false)
                }
                if case .exited(let code) = event { exits.append(code) }
            }
            session.launch(burst)
            try await waitFor("drained child exit") { !exits.isEmpty }
            #expect(exits == [7])
            #expect(session.terminal.string.hasPrefix("ABCDEFGHIJKLMNOPQRSTUVWXYZ"))
        }
    }
#endif
