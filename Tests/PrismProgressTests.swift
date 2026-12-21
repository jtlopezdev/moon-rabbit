// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismAnswersTwiceBeforeTheNextDraw() async throws {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        var endings = [Int32?]()
        var final = ""
        session.onEvent = { [weak session] event in
            if case .exited(let code) = event {
                endings.append(code)
                final = session?.terminal.string ?? ""
            }
        }
        session.launch(heldQuery)
        try await waitFor("waiting for the first key") { session.terminal.string.contains("ready") }
        try #require(session.send([120]))
        // Both independent reads must complete while the UI cannot publish a frame.
        try whileHoldingMainActor("the child to check both replies") { !session.process.running }
        #expect(session.terminal.string.contains("ready"))
        try await waitFor("published ending") { !endings.isEmpty }
        #expect(endings == [7])
        #expect(final.contains("answered"))
        #expect(session.terminal.string == final)
    }

    private var heldQuery: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty raw -echo || exit 1
            printf ready
            [ "$(/bin/dd bs=1 count=1 2>/dev/null)" = x ] || exit 2
            /bin/stty min 0 time 10 || exit 3
            for column in 3 8; do
                printf '\033[2;%sH\033[6n' "$column"
                actual=$(/bin/dd bs=1 count=6 2>/dev/null)
                [ "$actual" = "$(printf '\033[2;%sR' "$column")" ] || exit 4
            done
            printf '\033[Hanswered'
            exit 7
            """#)
    }
}

extension TerminalWindowTests {
    @Test
    func prismOrdersAKeyBetweenRepliesAcrossResize() async throws {
        let probe = ShellProbe(makeSession: startupSession)
        let session = try #require(probe.session as? PrismSession)
        defer { session.close() }
        session.launch(orderedInput)
        try await waitFor("waiting for replies") { session.terminal.string.contains("ready") }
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
        try await probe.waitForEnd()
        #expect(probe.endings == [.exited(7)])
        #expect(!session.outputDrainTimedOut)
    }

    private var orderedInput: ShellLaunchPlan {
        shellFixture(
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

extension TerminalWindowTests {
    @Test
    func prismDeliversEveryTitleBeforeExitAcrossMainTurns() async throws {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        var titles = [String]()
        var endings = [Int32?]()
        var atExit = [String]()
        session.onEvent = { event in
            switch event {
            case .titleChanged(let title): titles.append(title)
            case .exited(let code):
                endings.append(code)
                atExit = titles
            default: break
            }
        }
        session.launch(titlesThenQuestion)
        try await waitFor("ready for the burst") { session.terminal.string.contains("ready") }
        try #require(session.send([120]))
        try whileHoldingMainActor("reply before drawing") { !session.process.running }
        #expect(titles.isEmpty && endings.isEmpty)
        try await waitFor("final title and status") { !endings.isEmpty }
        #expect(endings == [7] && !session.outputDrainTimedOut)
        #expect(atExit == (1...130).map { "T\($0)" })
        #expect(titles == atExit)
    }

    private var titlesThenQuestion: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty raw -echo || exit 1
            printf ready
            [ "$(/bin/dd bs=1 count=1 2>/dev/null)" = x ] || exit 2
            /bin/stty min 0 time 10 || exit 3
            i=1
            while [ "$i" -le 130 ]; do
                printf '\033]2;T%s\007\033]7501;state=working:app=codex\007' "$i"
                i=$((i + 1))
            done
            printf '\033[6n'
            [ "$(/bin/dd bs=1 count=6 2>/dev/null)" = "$(printf '\033[1;6R')" ] || exit 4
            exit 7
            """#)
    }
}
