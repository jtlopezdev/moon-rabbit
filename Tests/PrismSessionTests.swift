// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import Testing

    @testable import MoonRabbit

    @MainActor
    private func prismFixture(_ frame: NSRect) -> any TerminalSession {
        startupSession(frame, copyActivity: nil, trialEnvironment: ["MOON_RABBIT_PRISM_LIVE": "1"])
    }

    extension TerminalWindowTests {
        @Test
        func prismRepliesInOrderAndDrainsFinalOutput() async throws {
            let probe = ShellProbe(makeSession: prismFixture)
            defer { probe.session.close() }
            let view = try #require(probe.session.view as? PrismTerminalView)
            probe.session.launch(
                shellFixture(
                    #"""
                    /bin/stty -echo -icanon min 0 time 20 || exit 1
                    [ "$(/bin/stty size)" = "\#(view.rows) \#(view.columns)" ] || exit 2
                    printf '\033[2;5H\033[6n\033[6n'
                    expected=$(printf '\033[2;5R\033[2;5R')
                    actual=$(/bin/dd bs=1 count=12 2>/dev/null)
                    [ "$actual" = "$expected" ] || exit 3
                    printf '\033[Hhello\033[?1049halt\033[?1049l世界'
                    exit 7
                    """#))
            try await probe.waitForEnd()
            #expect(probe.endings == [.exited(7)])
            #expect(view.string.contains("hello世界"))
            let file = String(decoding: probe.session.scrollbackExportData(), as: UTF8.self)
            #expect(file.hasPrefix("hello世界\n"))
            #expect(!file.contains("alt"))
        }

        @Test
        func prismTTYDeliveryThroughTheFirstResponder() async throws {
            let app = AppFixture(
                shellFixture(
                    #"""
                    /bin/stty -echo
                    printf 'ready'
                    IFS= read -r line
                    printf '\r\nresult<%s>' "$line"
                    """#),
                makeSession: prismFixture)
            defer { app.close() }
            let controller = try #require(app.delegate.controllers.first)
            let view = try #require(controller.terminalView as? PrismTerminalView)
            try await waitFor("prism prompt") { view.string.contains("ready") }
            for key in ["x", "x"] { try app.type(key, keyCode: 7, in: view) }
            try app.type("\r", keyCode: 36, in: view)
            try await waitFor("prism repeated keystrokes") { view.string.contains("result<xx>") }
        }
    }
#endif
