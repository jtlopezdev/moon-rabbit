// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalHostedAccessibilityTests {
    @Test
    func shellReceivesModeReportsInOrderBeforeDrawing() async throws {
        let (probe, session) = try ShellProbe.prism()
        try await session.launch(replyProbe(modeQuestions), until: "ready", for: "mode queries")
        try #require(session.send([120]))
        try whileHoldingMainActor("mode replies at the child") { !session.process.running }
        try await probe.expectEnd(.exited(7))
        #expect(session.terminal.string.contains("answered"))
    }
}

extension TerminalWindowTests {
    @Test(arguments: [
        (false, "waiting for the first key", "the child to check both replies", "published ending"),
        (true, "ready for the burst", "reply before drawing", "final title and status"),
    ])
    func prismRepliesBeforeDrawing(
        burst: Bool, ready: String, replied: String, published: String
    ) async throws {
        let session = PrismSession.child()
        let log = ReplyLog()
        session.onEvent = { [weak session] event in
            log.record(event, burst: burst, session: session)
        }
        try await session.launch(
            replyProbe(burst ? titleBurst : columnQuestions), until: "ready", for: ready)
        try #require(session.send([120]))
        // The child must finish while the UI cannot publish a frame.
        try whileHoldingMainActor(replied) { !session.process.running }
        if burst {
            #expect(log.titles.isEmpty && log.endings.isEmpty)
        } else {
            #expect(session.terminal.string.contains("ready"))
        }
        try await waitFor(published) { !log.endings.isEmpty }
        if burst {
            #expect(log.endings == [7] && !session.outputDrainTimedOut)
            #expect(log.atExit == (1...130).map { "T\($0)" })
            #expect(log.titles == log.atExit)
        } else {
            #expect(log.endings == [7])
            #expect(log.final.contains("answered"))
            #expect(session.terminal.string == log.final)
        }
    }

    @Test
    func prismOrdersAKeyBetweenRepliesAcrossResize() async throws {
        let (probe, session) = try ShellProbe.prism()
        try await session.launch(orderedInput, until: "ready", for: "waiting for replies")
        let query = Array("\u{1b}[18t".utf8)
        session.dataReceived(slice: query[...])
        session.dataReceived(slice: query.dropLast())
        let before = session.terminal.columns
        let oldFrame = session.terminal.frame
        session.terminal.setFrameSize(NSSize(width: oldFrame.width + 100, height: oldFrame.height))
        try #require(session.terminal.columns != before)
        try #require(session.send([120]))
        session.dataReceived(slice: query.suffix(1))
        try whileHoldingMainActor("ordered replies at the child") { !session.process.running }
        try await probe.expectEnd(.exited(7))
        #expect(!session.outputDrainTimedOut)
    }

    @Test
    func paneShowsDrainUncertaintyAlongsideTheExitStatus() {
        let session = CompositionSession(frame: .zero)
        let pane = TerminalPane(session: session)
        session.outputDrainTimedOut = true
        pane.receive(.exited(7))
        #expect(pane.tabTitle(homeDirectory: "/") == .shellEnded(.drainTimedOut(7)))
    }
}

@MainActor
private final class ReplyLog {
    var titles = [String]()
    var endings = [Int32?]()
    var atExit = [String]()
    var final = ""

    func record(_ event: TerminalSessionEvent, burst: Bool, session: PrismSession?) {
        switch event {
        case .titleChanged(let title) where burst: titles.append(title)
        case .exited(let code):
            endings.append(code)
            if burst { atExit = titles } else { final = session?.terminal.string ?? "" }
        default: break
        }
    }
}

private let modeQuestions = #"""
    printf '\033[8$p\033[?1007$p\033[c\033[6n'
    expected=$(printf '\033[8;0$y\033[?1007;0$y\033[?1;2c\033[1;6R')
    [ "$(/bin/dd bs=1 count="${#expected}" 2>/dev/null)" = "$expected" ] || exit 4
    printf '\033[?2004h\033[?2004$p\033[?2004$p\033[?2004l\033[?2004$p'
    expected=$(printf '\033[?2004;1$y\033[?2004;1$y\033[?2004;2$y')
    [ "$(/bin/dd bs=1 count="${#expected}" 2>/dev/null)" = "$expected" ] || exit 5
    printf '\033[Hanswered'
    """#

private let columnQuestions = #"""
    for column in 3 8; do
        printf '\033[2;%sH\033[6n' "$column"
        actual=$(/bin/dd bs=1 count=6 2>/dev/null)
        [ "$actual" = "$(printf '\033[2;%sR' "$column")" ] || exit 4
    done
    printf '\033[Hanswered'
    """#

private let titleBurst = #"""
    i=1
    while [ "$i" -le 130 ]; do
        printf '\033]2;T%s\007\033]7501;state=working:app=codex\007' "$i"
        i=$((i + 1))
    done
    printf '\033[6n'
    [ "$(/bin/dd bs=1 count=6 2>/dev/null)" = "$(printf '\033[1;6R')" ] || exit 4
    """#

private func replyProbe(_ actions: String) -> ShellLaunchPlan {
    shellFixture(
        #"""
        /bin/stty raw -echo || exit 1
        printf ready
        [ "$(/bin/dd bs=1 count=1 2>/dev/null)" = x ] || exit 2
        /bin/stty min 0 time 10 || exit 3
        \#(actions)
        exit 7
        """#)
}

private let orderedInput = shellFixture(
    #"""
    /bin/stty raw -echo min 0 time 10 || exit 1
    first=$(printf '\033[8;%s;%st' $(/bin/stty size))
    printf ready
    before=$(/bin/dd bs=1 count="$((${#first}+1))" 2>/dev/null)
    [ "$before" = "${first}x" ] || exit 2
    last=$(printf '\033[8;%s;%st' $(/bin/stty size))
    after=$(/bin/dd bs=1 count="${#last}" 2>/dev/null)
    [ "$after" = "$last" ] || exit 3
    exit 7
    """#)
