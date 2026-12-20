// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import Testing

    @testable import MoonRabbit

    extension TerminalWindowTests {
        private var editor: ShellLaunchPlan {
            shellFixture(
                #"""
                printf 'before-editor\r\n'
                /usr/bin/vim -Nu NONE -i NONE -n -X --noplugin \
                    -c 'call setline(1, "MOONEDIT")'
                status=$?
                printf 'back:%s' "$status"
                exit "$status"
                """#)
        }

        @Test
        func prismEditsInVimAndReturnsToTheOriginalPage() async throws {
            let probe = ShellProbe(makeSession: { PrismSession(frame: $0) })
            defer { probe.session.close() }
            let session = try #require(probe.session as? PrismSession)
            let view = session.terminal
            session.launch(editor)
            try await waitFor("clean Vim buffer") { view.string.contains("MOONEDIT") }
            #expect(!view.string.contains("before-editor"))
            session.send(Array("Aok\u{1b}".utf8))
            try await waitFor("inserted text") { view.string.contains("MOONEDITok") }
            session.send(Array(":if getline(1) !=# 'MOONEDITok' | cquit | endif\r:qa!\r".utf8))
            try await probe.waitForEnd()
            #expect(probe.endings == [.exited(0)])
            #expect(view.string.contains("before-editor") && view.string.contains("back:0"))
            #expect(!view.string.contains("MOONEDIT"))
        }

        @Test
        func prismRefusedInputAndAReplyPreserveThePendingRecipient() async throws {
            let probe = ShellProbe(makeSession: { PrismSession(frame: $0) })
            defer { probe.session.close() }
            let session = try #require(probe.session as? PrismSession)
            session.launch(
                shellFixture(
                    #"""
                    /bin/stty -echo
                    printf 'ready'
                    IFS= read -r line || exit 2
                    [ "$line" = "$(printf '\033[1;6Rok')" ] || exit 3
                    """#))
            try await waitFor("ready reader") { session.terminal.string.contains("ready") }
            let insert = try #require(session.prepareFileInsertion())
            session.send(Array(repeating: 120, count: 1_048_577))
            session.dataReceived(slice: [27, 91, 54, 110])
            await drainTerminalCallbacks()
            insert("ok")
            insert("duplicate")
            session.send([13])
            try await probe.waitForEnd()
            #expect(probe.endings == [.exited(0)])
        }
    }
#endif
