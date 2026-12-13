// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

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
    fileprivate func launchToExit() {
        session.launch(shellFixture("printf 'last-output\\n'; exit 7"))
        (session as? CompositionSession)?.exit(7, output: Data("last-output\n".utf8))
    }

    fileprivate func launchWaitingChild() async throws {
        session.launch(shellFixture("printf 'ready\\n'; IFS= read -r line"))
        if session is CompositionSession { return }
        try await waitFor("the child to be ready") {
            String(decoding: self.session.scrollbackExportData(), as: UTF8.self).contains("ready")
        }
    }
}

extension TerminalWindowTests {
    // A distinct folder exposes a replaced launch even if isRunning stays false.
    private var secondLaunch: ShellLaunchPlan {
        shellFixture("IFS= read -r line").startingIn("/private/var")
    }

    @Test(arguments: SessionImplementation.allCases)
    func closingBeforeLaunchPermanentlyDisablesLaunch(_ source: SessionImplementation) async {
        let probe = ShellProbe(makeSession: source.factory)
        let session = probe.session
        defer { session.close() }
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

    @Test(arguments: SessionImplementation.allCases)
    func aNaturalExitConsumesThePanesOnlyLaunch(_ source: SessionImplementation) async throws {
        var output = Data()
        let probe = ShellProbe(makeSession: source.factory) { session in
            #expect(!session.canLaunch && !session.isRunning && !session.isClosed)
            output = session.scrollbackExportData()
            #expect(String(decoding: output, as: UTF8.self).contains("last-output"))
        }
        let session = probe.session
        defer { session.close() }
        probe.launchToExit()
        try await probe.waitForEnd()
        #expect(probe.endings == [.exited(7)])
        #expect(!session.canLaunch && !session.isRunning && !session.isClosed)
        #expect(session.scrollbackExportData() == output)

        session.launch(secondLaunch)
        #expect(!session.isClosed && !session.canLaunch && !session.isRunning)
        #expect(session.directorySample().launch == "/private/tmp")
        #expect(session.scrollbackExportData() == output)
        #expect(session.close() == nil)
        #expect(session.isClosed)
        await drainTerminalCallbacks()
        #expect(probe.endings == [.exited(7)])
    }

    @Test(arguments: SessionImplementation.allCases)
    func closingARunningSessionTwiceDeliversOneExit(_ source: SessionImplementation) async throws {
        let probe = ShellProbe(makeSession: source.factory) { session in
            #expect(session.isClosed && !session.canLaunch && !session.isRunning)
        }
        let session = probe.session
        defer { session.close() }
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

    @Test
    func failedLaunchConsumesTheOnlyLaunchWithoutReportingAnExit() async throws {
        let probe = ShellProbe(makeSession: startupSession)
        let session = probe.session
        defer { session.close() }
        session.launch(secondLaunch.startingIn("/dev/null"))
        try await probe.waitForEnd()
        #expect(probe.endings == [.launchFailed])
        #expect(!session.isClosed && !session.canLaunch && !session.isRunning)
        session.launch(secondLaunch)
        #expect(!session.isClosed && !session.canLaunch && !session.isRunning)
        #expect(session.close() == nil)
        #expect(session.isClosed)
        await drainTerminalCallbacks()
        #expect(probe.endings == [.launchFailed])
    }
}
