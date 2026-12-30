// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import MoonPrism
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismHonorsTheShellsBackwardTabCapability() async throws {
        let probe = ShellProbe(makeSession: startupSession)
        defer { probe.session.close() }
        let view = try #require(probe.session.view as? PrismTerminalView)
        probe.session.launch(
            shellFixture(
                #"""
                /bin/stty -echo -icanon -opost min 0 time 20 || exit 1
                printf '\033[2;1H\t\t\033[6n'
                # Use the system entry for the child's TERM, even with a private ~/.terminfo.
                TERMINFO=/usr/share/terminfo /usr/bin/tput cbt || exit 2
                printf '\033[6nX\033[2Z\033[6nY'
                expected=$(printf '\033[2;17R\033[2;9R\033[2;1R')
                actual=$(/bin/dd bs=1 count="${#expected}" 2>/dev/null)
                [ "$actual" = "$expected" ] || exit 3
                """#))
        try await probe.waitForEnd()
        #expect(probe.endings == [.exited(0)])
        #expect(view.string.hasPrefix("\nY       X\n"))
    }

    @Test
    func prismRepliesInOrderAndDrainsFinalOutput() async throws {
        let probe = ShellProbe(makeSession: startupSession)
        defer { probe.session.close() }
        let view = try #require(probe.session.view as? PrismTerminalView)
        let prediction = try predictExchange(view.smokeSession.machine)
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
        #expect(file.utf8.elementsEqual(prediction.utf8))
        #expect(file.hasPrefix("hello世界\n"))
        #expect(!file.contains("alt"))
    }

    // Predict from a copy before the PTY exists. The child independently
    // checks both replies before it sends the assumed second observation.
    private func predictExchange(_ initial: LiveSession) throws -> String {
        var branch = initial
        try #require(branch.start() == true)
        let query = Array("\u{1b}[2;5H\u{1b}[6n\u{1b}[6n".utf8)
        let answer = LiveEffect.reply(Array("\u{1b}[2;5R".utf8))
        let result = branch.replay([.output(query)])
        try #require(result.effects == [[answer, answer]])
        let text = Array("\u{1b}[Hhello\u{1b}[?1049halt\u{1b}[?1049l世界".utf8)
        let finish = result.state.replay([.output(text)])
        #expect(finish.effects == [[]])
        #expect(initial.phase == .ready)
        return finish.state.export()
    }

    @Test
    func prismTTYDeliveryThroughTheFirstResponder() async throws {
        let app = try HostedCommandWindow(
            shellFixture(
                #"""
                /bin/stty -echo
                printf 'ready'
                IFS= read -r line
                printf '\r\nresult<%s>' "$line"
                """#),
            makeSession: startupSession)
        defer { app.close() }
        let controller = app.controller
        let view = try #require(controller.terminalView as? PrismTerminalView)
        try await waitFor("prism prompt") { view.string.contains("ready") }
        for key in ["x", "x"] { try app.type(key, in: view) }
        try app.key(.return, in: view)
        try await waitFor("prism repeated keystrokes") { view.string.contains("result<xx>") }
    }
}
