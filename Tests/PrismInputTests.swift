// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import SwiftTerm
    import Testing

    @testable import MoonRabbit

    extension TerminalWindowTests {
        @Test
        func prismPublishesTitleBeforeAttentionAndStopsAfterClose() async throws {
            let session = PrismSession(frame: TerminalWindow.defaultContentRect)
            defer { session.close() }
            session.launch(shellFixture("printf ready; IFS= read -r line"))
            try await waitFor("waiting reader") { session.terminal.string.contains("ready") }
            var events = [String]()
            session.onEvent = { [weak session] event in
                if case .titleChanged(let title) = event { events.append(title) }
                if case .programStatusesChanged = event {
                    events.append("attention")
                    session?.close()
                }
            }
            let title = "[ ! ] Action Required | Fixture question"
            let output = "\u{1b}]7501;state=working:app=codex\u{7}\u{1b}]0;\(title)\u{7}"
            session.dataReceived(slice: Array(output.utf8)[...])
            await drainTerminalCallbacks()
            #expect(events == [title, "attention"])
            #expect(session.isClosed)
        }

        @Test
        func prismBracketsPasteAndRejectsControlTextAndStaleDeliveries() async throws {
            let probe = ShellProbe(makeSession: { PrismSession(frame: $0) })
            defer { probe.session.close() }
            let session = try #require(probe.session as? PrismSession)
            session.launch(
                shellFixture(
                    #"""
                    /bin/stty -echo
                    printf '\033[?2004hready'
                    IFS= read -r line
                    [ "$line" = "$(printf 'x\033[200~ok\033[201~')" ] || exit 2
                    """#))
            try await waitFor("bracketed paste") { session.bracketedPaste }
            let stale = try #require(session.prepareFileInsertion())
            session.paste("bad\ninput")
            session.send([120])
            stale("bad")
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            board.setString("ok", forType: .string)
            session.terminal.clipboard = board
            session.terminal.paste(nil)
            session.send([13])
            try await probe.waitForEnd()
            #expect(probe.endings == [.exited(0)])
        }

        @Test
        func prismAttentionExpiresAnExitedJobAndAcknowledgesRealInput() async throws {
            let attention = PrismAttention()
            let dead = TerminalForegroundJob(shellPID: 1, shellGroup: 1, group: Int32.max)
            attention.receive(status: "state=blocked:id=job", job: dead)
            #expect(attention.episodes.current[.needsInput] != nil)
            try await waitFor("job departure") { attention.episodes.current.isEmpty }
            attention.receive(status: "state=done", job: nil)
            #expect(attention.episodes.current[.resultReady] != nil)
            attention.acknowledge()
            #expect(attention.episodes.current.isEmpty)
            attention.receive(status: "state=blocked", job: nil)
            attention.receive(status: "state=clear", job: nil)
            attention.receive(status: "bad", job: nil)
            #expect(attention.episodes.current.isEmpty)
        }

        @Test
        func prismRunsInteractiveZshWithoutUserConfiguration() async throws {
            let probe = ShellProbe(makeSession: { PrismSession(frame: $0) })
            defer { probe.session.close() }
            let session = try #require(probe.session as? PrismSession)
            session.launch(
                ShellLaunchPlan(
                    executable: "/bin/zsh", arguments: ["-f", "-i"], argumentZero: "zsh",
                    directory: "/private/tmp",
                    environment: ["PROMPT": "ready> ", "HISTFILE": "/dev/null"]))
            try await waitFor("interactive zsh") { session.bracketedPaste }
            let insert = try #require(session.prepareFileInsertion())
            insert("printf '\\145\\166\\151\\144\\145\\156\\143\\145'; exit 9")
            session.send([13])
            try await probe.waitForEnd()
            #expect(probe.endings == [.exited(9)])
            #expect(session.terminal.string.contains("evidence"))
        }
    }
#endif
