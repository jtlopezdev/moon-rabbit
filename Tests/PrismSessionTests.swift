// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import MoonPrism

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [(true, Int32(0), "\nY       X\n"), (false, 7, "hello世界")])
    func prismShellChecksReplies(backTab: Bool, status: Int32, expected: String) async throws {
        let probe = ShellProbe(makeSession: startupSession)
        defer { probe.session.close() }
        let view = try #require(probe.session.view as? PrismTerminalView)
        let prediction = backTab ? nil : try predictExchange(view.smokeSession.machine)
        probe.session.runShell(backTab ? backwardTab : exchange(in: view))
        try await probe.expectEnd(.exited(status))
        if let prediction {
            #expect(view.string.contains(expected))
            let file = String(decoding: probe.session.scrollbackExportData(), as: UTF8.self)
            #expect(file.utf8.elementsEqual(prediction.utf8))
            #expect(file.hasPrefix(expected + "\n"))
            #expect(!file.contains("alt"))
        } else {
            #expect(view.string.hasPrefix(expected))
        }
    }

    private func exchange(in view: PrismTerminalView) -> String {
        #"""
        /bin/stty -echo -icanon min 0 time 20 || exit 1
        [ "$(/bin/stty size)" = "\#(view.rows) \#(view.columns)" ] || exit 2
        printf '\033[2;5H\033[6n\033[6n'
        expected=$(printf '\033[2;5R\033[2;5R')
        actual=$(/bin/dd bs=1 count=12 2>/dev/null)
        [ "$actual" = "$expected" ] || exit 3
        printf '\033[Hhello\033[?1049halt\033[?1049l世界'
        exit 7
        """#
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
            makeSession: startupSession
        ).scoped()
        let view = try #require(app.controller.terminalView as? PrismTerminalView)
        try await view.waitForText("ready", for: "prism prompt")
        for key in ["x", "x"] { try app.type(key, in: view) }
        try app.key(.return, in: view)
        try await view.waitForText("result<xx>", for: "prism repeated keystrokes")
    }

    @Test
    func prismEditsInVimAndReturnsToTheOriginalPage() async throws {
        let (probe, session) = try ShellProbe.prism { PrismSession(frame: $0) }
        let view = session.terminal
        session.launch(editor)
        try await view.waitForText("MOONEDIT", for: "clean Vim buffer")
        #expect(!view.string.contains("before-editor"))
        session.sendText("Aok\u{1b}")
        try await view.waitForText("MOONEDITok", for: "inserted text")
        session.sendText(":if getline(1) !=# 'MOONEDITok' | cquit | endif\r:qa!\r")
        try await probe.expectEnd(.exited(0))
        #expect(view.string.contains("before-editor") && view.string.contains("back:0"))
        #expect(!view.string.contains("MOONEDIT"))
    }

    @Test
    func prismRefusedInputAndAReplyPreserveThePendingRecipient() async throws {
        let (probe, session) = try ShellProbe.prism { PrismSession(frame: $0) }
        session.runShell(
            #"""
            /bin/stty -echo
            printf 'ready'
            IFS= read -r line || exit 2
            [ "$line" = "$(printf '\033[1;6Rok')" ] || exit 3
            """#)
        try await session.terminal.waitForText("ready", for: "ready reader")
        let insert = try #require(session.prepareFileInsertion())
        session.send(Array(repeating: 120, count: 1_048_577))
        session.dataReceived(slice: [27, 91, 54, 110])
        await drainTerminalCallbacks()
        insert("ok")
        insert("duplicate")
        session.send([13])
        try await probe.expectEnd(.exited(0))
    }

    @Test
    func prismSplitRechecksTheRecipientBeforeDeliveringInput() async throws {
        let app = try HostedCommandWindow(splitFixture, makeSession: { PrismSession(frame: $0) })
            .scoped()
        let controller = app.controller
        let left = try #require(controller.focusedCommandSession as? PrismSession)
        try await left.terminal.waitForText("pid:", for: "first shell")
        let prepared = try #require(left.prepareFileInsertion())
        try app.split(.right)
        let right = try #require(controller.focusedCommandSession as? PrismSession)
        try #require(left !== right)
        try await right.terminal.waitForText("pid:", for: "second shell")
        prepared("wrong")
        left.paste("wrong")
        try app.type("r", in: right.terminal)
        try app.key(.return, in: right.terminal)
        try await right.terminal.waitForText("reply:r:", for: "right child")
        #expect(!left.terminal.string.contains("reply:"))
        try app.focusOtherPane()
        try app.type("l", in: left.terminal)
        try app.key(.return, in: left.terminal)
        try await left.terminal.waitForText("reply:l:", for: "left child")
        #expect(!right.terminal.string.contains("reply:l:"))
    }

    @Test
    func prismReadsSoftWrapsFromTheActivePage() async throws {
        let (probe, session) = try ShellProbe.prism { PrismSession(frame: $0) }
        let text = String(repeating: "x", count: session.terminal.columns + 1)
        session.launch(shellFixture("printf '\(text)'"))
        try await probe.waitForEnd()
        #expect(
            session.captureReading(.viewport, byteLimit: text.utf8.count) == .retained(text))
        #expect(session.captureReading(.viewport, byteLimit: 1) == .exceedsLimit)
    }
}

private let editor = shellFixture(
    #"""
    printf 'before-editor\r\n'
    /usr/bin/vim -Nu NONE -i NONE -n -X --noplugin \
        -c 'call setline(1, "MOONEDIT")'
    status=$?
    printf 'back:%s' "$status"
    exit "$status"
    """#)

private let backwardTab = #"""
    /bin/stty -echo -icanon -opost min 0 time 20 || exit 1
    printf '\033[2;1H\t\t\033[6n'
    # Use the system entry for the child's TERM, even with a private ~/.terminfo.
    TERMINFO=/usr/share/terminfo /usr/bin/tput cbt || exit 2
    printf '\033[6nX\033[2Z\033[6nY'
    expected=$(printf '\033[2;17R\033[2;9R\033[2;1R')
    actual=$(/bin/dd bs=1 count="${#expected}" 2>/dev/null)
    [ "$actual" = "$expected" ] || exit 3
    """#

extension TerminalWindowTests {
    @Test
    func prismKeepsScrollbackWithoutClaimingPromptCommands() async throws {
        let (app, controller, window) = try AppFixture(
            shellFixture("jot 150; echo history-ready; read -r done"), makeSession: startupSession
        ).openWindow()
        let session = try #require(controller.focusedCommandSession as? PrismSession)
        app.selectMenuSource(window)
        try await waitFor("the Prism history fixture") {
            session.hasScrollableHistory && session.terminal.string.contains("history-ready")
        }
        let menu = try #require(app.application.mainMenu)
        let edit = try #require(menu.item(withTitle: "Edit")?.submenu)
        edit.update()
        #expect(edit.item(withTitle: "Clear Scrollback")?.isEnabled == true)
        try checkPrismPromptKeys(window, app: app)
        let view = try #require(menu.item(withTitle: "View")?.submenu)
        view.update()
        let live = try #require(view.item(withTitle: "Return to Live"))
        #expect(!live.isEnabled)
        session.terminal.onScroll?(Int.max)
        try #require(session.isScrolledBack)
        try checkPrismPromptKeys(window, app: app)
        try #require(live.isEnabled && live.isAccessibilityEnabled())
        view.performActionForItem(at: view.index(of: live))
        #expect(!session.isScrolledBack && session.terminal.string.contains("history-ready"))
    }

    private func checkPrismPromptKeys(_ window: NSWindow, app: AppFixture) throws {
        let menu = try #require(app.application.mainMenu)
        let view = try #require(menu.item(withTitle: "View")?.submenu)
        view.update()
        let titles = [
            "Previous Prompt", "Next Prompt", "Jump to Last Failed Command",
            "Select Last Command Output",
        ]
        for title in titles {
            let item = try #require(view.item(withTitle: title))
            #expect(!item.isEnabled && !item.isAccessibilityEnabled())
        }
        for (key, code) in [("\u{F700}", 126), ("\u{F701}", 125)] {
            let event = try app.keyEvent(
                key, keyCode: UInt16(code), in: window, modifiers: .command)
            #expect(!menu.performKeyEquivalent(with: event))
        }
    }

    @Test
    func historyDispatchRechecksCapabilityAfterMenuValidation() throws {
        let sessions = CompositionSessions()
        let app = try HostedCommandWindow(.emptyScript, makeSession: sessions.make).scoped()
        let session = try #require(sessions.created.first)
        let item = try app.item("Previous Prompt", in: "View")
        try #require(try app.command(item.title, in: "View").enabled)
        session.supportsSemanticHistory = false
        // Bypass revalidation so the real command must defend against this stale action.
        try app.sendStaleAction(item)
        #expect(session.historyActions.isEmpty)
        session.supportsSemanticHistory = true
        try app.command(item.title, in: "View").activate {
            session.historyActions == [.previousPrompt]
        }
    }
}
