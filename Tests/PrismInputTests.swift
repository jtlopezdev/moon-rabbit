// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismPublishesTitleBeforeAttentionAndStopsAfterClose() async throws {
        let session = PrismSession.child()
        try await session.launch(
            .prompt("ready"), until: "ready", for: "waiting reader")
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
        session.receive(output)
        await drainTerminalCallbacks()
        #expect(events == [title, "attention"])
        #expect(session.isClosed)
    }

    @Test
    func prismBracketsPasteAndRejectsControlTextAndStaleDeliveries() async throws {
        let (probe, session) = try ShellProbe.prism { PrismSession(frame: $0) }
        session.runShell(
            #"""
            /bin/stty -echo
            printf '\033[?2004hready'
            IFS= read -r line
            [ "$line" = "$(printf 'x\033[200~ok\033[201~')" ] || exit 2
            """#)
        try await waitFor("bracketed paste") { session.bracketedPaste }
        let stale = try #require(session.prepareFileInsertion())
        session.paste("bad\u{1b}[201~input")
        session.send([120])
        stale("bad")
        let board = privatePasteboard()
        board.setString("ok", forType: .string)
        session.terminal.clipboard = board
        session.terminal.paste(nil)
        session.send([13])
        try await probe.expectEnd(.exited(0))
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
        let (probe, session) = try ShellProbe.prism { PrismSession(frame: $0) }
        session.launch(
            ShellLaunchPlan(
                executable: "/bin/zsh", arguments: ["-f", "-i"], argumentZero: "zsh",
                directory: "/private/tmp",
                environment: ["PROMPT": "ready> ", "HISTFILE": "/dev/null"]))
        try await waitFor("interactive zsh") { session.bracketedPaste }
        let insert = try #require(session.prepareFileInsertion())
        insert("printf '\\145\\166\\151\\144\\145\\156\\143\\145'; exit 9")
        session.send([13])
        try await probe.expectEnd(.exited(9))
        #expect(session.terminal.string.contains("evidence"))
    }
}

extension TerminalWindowTests {
    @Test
    func prismResizeChangesTheActualChildAndItsNextReply() async throws {
        let app = try HostedCommandWindow(
            sizeProbe,
            makeSession: { PrismSession(frame: $0) }
        ).scoped()
        let controller = app.controller
        let window = app.window
        let view = try #require(controller.terminalView as? PrismTerminalView)
        try await eventually(window.title == "Geometry" && view.string.contains("size:"))
        let initial = "\(view.rows) \(view.columns)"
        try await view.waitForText("size:" + initial, for: "the first child report")
        window.setContentSize(NSSize(width: 904, height: 511))
        view.layoutSubtreeIfNeeded()
        let final = "\(view.rows) \(view.columns)"
        #expect(final != initial)
        try app.key(.return, in: view)
        try await view.waitForText("after:" + final, for: "matching ioctl and reply")
    }

    @Test
    func prismShellFeedbackAndCleanup() async throws {
        let session = PrismSession.child()
        session.sound = {}
        var notices = [String]()
        var bells = 0
        var attention = 0
        session.onNotification = { notices.append($0.body) }
        session.onEvent = { event in
            if case .bell = event { bells += 1 }
            if case .programStatusesChanged = event { attention += 1 }
        }
        session.launch(attentionProbe)
        session.runShell("exit 1")
        try await eventually(!notices.isEmpty && session.terminal.string.contains("waiting"))
        #expect(notices == ["notice"] && bells == 1 && attention == 1)
        #expect(session.attentionEpisodes[.needsInput] != nil)
        #expect(session.directorySample().current == "/private/tmp")
        #expect(session.foregroundActivity() == .shell)
        #expect(session.closeActivity().foreground == .shell)
        try await closePrism(session)
    }

    private func closePrism(_ session: PrismSession) async throws {
        let complete = try #require(session.close())
        #expect(session.close() == nil)
        #expect(session.isClosed && !session.isRunning && !session.canLaunch)
        #expect(session.attentionEpisodes.isEmpty)
        let last = session.terminal.string
        session.send([120])
        session.dataReceived(slice: [66])
        try await waitFor("prism child reaped") { complete() }
        await drainTerminalCallbacks()
        #expect(session.terminal.string == last)
        #expect(session.prepareFileInsertion() == nil)
    }

    @Test
    func prismFailedLaunchEndsOnce() async throws {
        let probe = ShellProbe(makeSession: { PrismSession(frame: $0) })
        defer { probe.session.close() }
        let missing = "/private/tmp/missing-" + UUID().uuidString
        probe.session.launch(shellFixture("echo impossible").startingIn(missing))
        try await probe.expectEnd(.launchFailed)
        #expect(!probe.session.canLaunch)
        #expect(!probe.session.isRunning)
    }

    @Test
    func prismScrollbackAndSelectionSurviveAnExitedChild() async throws {
        let (probe, session) = try ShellProbe.prism(scoped: false) { PrismSession(frame: $0) }
        let view = session.terminal
        let script = #"""
            printf 'first\r\n'
            i=0
            while [ "$i" -lt 100 ]; do printf 'line%s\n' "$i"; i=$((i+1)); done
            printf '\033[38;2;32;80;80;48;5;10;1mFINAL\033[8msecret\033[m'
            """#
        session.runShell(script)
        try await probe.waitForEnd()
        #expect(session.hasScrollableHistory && !session.isScrolledBack)
        #expect(view.string.contains("FINAL") && !view.string.contains("secret"))
        view.onScroll?(Int.max)
        #expect(session.isScrolledBack && view.string.hasPrefix("first"))
        try checkPrismReading(session)
        session.performHistoryAction(.returnToLive)
        #expect(view.string.contains("FINAL"))
        session.clearScrollback()
        let file = String(decoding: session.scrollbackExportData(), as: UTF8.self)
        #expect(!file.contains("secret") && !file.contains("first") && file.contains("FINAL"))
        session.close()
        #expect(session.captureReading(.viewport, byteLimit: 100) == .unavailable)
    }

    private func checkPrismReading(_ session: PrismSession) throws {
        let view = session.terminal
        #expect(session.captureReading(.selection, byteLimit: 64) == .unavailable)
        view.select(0..<5)
        #expect(session.selectionIsActive)
        #expect(session.captureReading(.selection, byteLimit: 5) == .retained("first"))
        #expect(session.captureReading(.selection, byteLimit: 4) == .exceedsLimit)
        view.selectedRanges = prismRanges(0..<1, 2..<3)
        #expect(session.captureReading(.selection, byteLimit: 3) == .retained("f\nr"))
        #expect(session.captureReading(.selection, byteLimit: 2) == .exceedsLimit)
        session.optionAsMetaKey = true
        #expect(session.optionAsMetaKey)
        session.applyFont(TerminalFontPreference.systemFont)
        session.zoomText(.increase)
        let size = try #require(view.font?.pointSize)
        session.zoomText(.decrease)
        #expect(view.font?.pointSize == size - 1)
    }
}

private let sizeProbe = shellFixture(
    #"""
    /bin/stty -echo
    printf '\033]0;Geometry\007size:'; /bin/stty size
    IFS= read -r line || exit 2
    /bin/stty -icanon min 0 time 20
    printf '\033[18t'
    size="$(/bin/stty size)"
    expected=$(printf '\033[8;%s;%st' $size)
    n=$(printf %s "$expected" | /usr/bin/wc -c)
    actual=$(/bin/dd bs=1 count="$((n))" 2>/dev/null)
    [ "$actual" = "$expected" ] || exit 3
    printf 'after:%s' "$size"
    """#)

private let attentionProbe = shellFixture(
    #"""
    printf '\033]9;notice\007\007\033]7501;state=blocked\007'
    printf '\033]7501;state=blocked\007waiting'
    IFS= read -r line
    """#)
