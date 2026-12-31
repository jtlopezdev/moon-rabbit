// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Darwin
import Foundation
import SwiftTerm
import Synchronization

@testable import MoonRabbit

enum SessionImplementation: CaseIterable {
    case startup, composition

    @MainActor
    var factory: TerminalSessionFactory {
        switch self {
        case .startup: return startupSession
        case .composition: return { CompositionSession(frame: $0) }
        }
    }
}

extension ShellProbe {
    fileprivate func launchToExit(orFailWith invalid: ShellLaunchPlan?) {
        if let invalid { return session.launch(invalid) }
        session.launch(shellFixture("printf 'last-output\\n'; exit 7"))
        (session as? CompositionSession)?.exit(7, output: Data("last-output\n".utf8))
    }

    fileprivate func launchWaitingChild() async throws {
        session.launch(.prompt("'ready\\n'"))
        if session is CompositionSession { return }
        try await waitFor("the child to be ready") {
            String(decoding: self.session.scrollbackExportData(), as: UTF8.self).contains("ready")
        }
    }
}

extension TerminalWindowTests {
    // A distinct folder exposes a replaced launch even if isRunning stays false.

    @Test(arguments: SessionImplementation.allCases)
    func closingBeforeLaunchPermanentlyDisablesLaunch(_ source: SessionImplementation) async {
        let probe = ShellProbe(makeSession: source.factory)
        let session = probe.session.scoped()
        #expect(session.canLaunch && !session.isRunning && !session.isClosed)
        #expect(session.close() == nil)
        #expect(session.isClosed && !session.canLaunch)
        session.launch(secondLaunch)
        #expect(session.directorySample().launch == nil)
        #expect(session.isClosed && !session.canLaunch && !session.isRunning)
        #expect(session.close() == nil)
        await drainTerminalCallbacks()
        #expect(probe.endings.isEmpty)
    }

    @Test(arguments: [
        (SessionImplementation.startup, ShellProbe.End.exited(7)),
        (.composition, .exited(7)), (.startup, .launchFailed),
    ])
    func finishedSessionRejectsRelaunch(_ source: SessionImplementation, ending: ShellProbe.End)
        async throws
    {
        var output = Data()
        let probe = ShellProbe(makeSession: source.factory) { session in
            #expect(!session.canLaunch && !session.isRunning && !session.isClosed)
            output = session.scrollbackExportData()
            #expect(ending == .launchFailed || output.contains(Data("last-output".utf8)))
        }
        let session = probe.session.scoped()
        probe.launchToExit(
            orFailWith: ending == .launchFailed ? secondLaunch.startingIn("/dev/null") : nil)
        try await probe.waitForEnd()
        #expect(probe.endings == [ending])
        #expect(!session.canLaunch && !session.isRunning && !session.isClosed)
        if ending != .launchFailed { #expect(session.scrollbackExportData() == output) }
        session.launch(secondLaunch)
        #expect(!session.isClosed && !session.canLaunch && !session.isRunning)
        if ending != .launchFailed {
            #expect(session.directorySample().launch == "/private/tmp")
            #expect(session.scrollbackExportData() == output)
        }
        #expect(session.close() == nil)
        #expect(session.isClosed)
        await drainTerminalCallbacks()
        #expect(probe.endings == [ending])
    }

    @Test(arguments: SessionImplementation.allCases)
    func closingARunningSessionTwiceDeliversOneExit(_ source: SessionImplementation) async throws {
        let probe = ShellProbe(makeSession: source.factory) { session in
            #expect(session.isClosed && !session.canLaunch && !session.isRunning)
        }
        let session = probe.session.scoped()
        try await probe.launchWaitingChild()
        try #require(session.isRunning && !session.canLaunch)
        session.launch(secondLaunch)
        #expect(session.isRunning && !session.canLaunch && !session.isClosed)
        #expect(session.directorySample().launch == "/private/tmp")
        #expect(probe.endings.isEmpty)
        let reaped = try #require(session.close())
        #expect(session.isClosed && !session.canLaunch)
        #expect(session.close() == nil)
        try await waitFor("the child to be reaped") { reaped() }
        try await probe.waitForEnd()
        #expect(probe.endings.count == 1)
        #expect(!probe.endings.contains(.launchFailed))
        #expect(session.isClosed && !session.canLaunch && !session.isRunning)
    }
}

extension TerminalWindowTests {
    @Test
    func closeStopsDirectoryReportsAndStillDeliversTheChildExit() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect).scoped()
        let terminal = try #require(session.view as? LocalProcessTerminalView)
        var directoryReports = 0
        var childExits = 0
        session.onEvent = { event in
            if case .directoryReported = event { directoryReports += 1 }
            if case .exited = event { childExits += 1 }
        }
        let script = #"printf '\033]7;file:///private/tmp\007'; IFS= read -r line"#
        session.launch(shellFixture(script))
        try await waitFor("the child's first directory report") { directoryReports == 1 }

        session.close()
        terminal.hostCurrentDirectoryUpdate(source: terminal, directory: "file:///private/etc")
        try await waitFor("the closed child's exit") { childExits == 1 }
        #expect(directoryReports == 1)
    }

    @Test
    func closeStopsLaunchFailureCallbacks() throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect).scoped()
        let terminal = try #require(session.view as? LocalProcessTerminalView)
        let delegate = try #require(terminal.processDelegate)
        var failures = 0
        session.onEvent = { event in
            if case .launchFailed = event { failures += 1 }
        }

        delegate.processFailedToStart(source: terminal, error: .forkFailed(EAGAIN))
        #expect(failures == 1)
        session.close()
        delegate.processFailedToStart(source: terminal, error: .forkFailed(EAGAIN))
        #expect(failures == 1)
    }

    @Test(arguments: SessionImplementation.allCases)
    func closeImmediatelyHidesBothAttentionEpisodes(_ source: SessionImplementation) async throws {
        let probe = ShellProbe(makeSession: source.factory) { session in
            #expect(session.attentionEpisodes.isEmpty)
        }
        let session = probe.session
        defer { session.close() }
        let reaped = Mutex(false)
        let fixture = session as? CompositionSession
        fixture?.childReaped = { reaped.withLock { $0 } }
        try await launchWithBothEpisodes(session)
        let watch = session.close()
        #expect(session.attentionEpisodes.isEmpty)
        #expect(session.close() == nil)
        if let fixture {
            let isReaped = try #require(watch)
            #expect(!isReaped())
            reaped.withLock { $0 = true }
            #expect(isReaped())
            #expect(probe.endings.isEmpty)
            fixture.exit(nil)
        }
        try await probe.waitForEnd()
        #expect(probe.endings.count == 1)
        #expect(!probe.endings.contains(.launchFailed))
        #expect(session.attentionEpisodes.isEmpty)
    }

    private func launchWithBothEpisodes(_ session: any TerminalSession) async throws {
        session.launch(ProgramBadgeFixture.shell)
        if let fixture = session as? CompositionSession {
            fixture.latestProgramStatuses = [
                ProgramStatus(id: "", state: .done, isAcknowledged: false),
                ProgramStatus(id: "prompt", state: .blocked, isAcknowledged: false),
            ]
        } else {
            let prism = try #require(session as? PrismSession)
            try #require(prism.send(Array("done-with-blocked-child\n".utf8)))
        }
        try await eventually(session.attentionEpisodes.count, equals: 2)
    }

    @Test
    func releasingProgramAttentionCancelsItsPendingPoll() async throws {
        let terminal = LocalProcessTerminalView(frame: TerminalWindow.defaultContentRect)
        defer { terminal.updateUiClosed() }
        var enteredWait = false
        var cancelledWait = false
        var attention: TerminalProgramAttention? = TerminalProgramAttention(
            terminal: terminal,
            wait: {
                enteredWait = true
                defer { cancelledWait = Task.isCancelled }
                try await Task.sleep(for: .seconds(30))
            },
            foregroundJob: { TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 11) })
        terminal.setHostEventReceiver(try #require(attention?.receiver))
        terminal.feed(text: "\u{1b}]7501;state=blocked\u{7}")
        try #require(attention?.attentionEpisodes[.needsInput] != nil)
        attention?.watch()
        try await waitFor("the program attention poll to begin") { enteredWait }

        attention = nil
        try await waitFor("the discarded program attention poll to be cancelled") { cancelledWait }
    }
}

private let secondLaunch = ShellLaunchPlan.waitingForInput.startingIn("/private/var")
