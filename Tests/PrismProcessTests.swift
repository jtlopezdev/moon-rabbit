// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Synchronization
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismLaunchReportsTheFallbackEvenWhenTheProgramExits127() async throws {
        let probe = ShellProbe(makeSession: startupSession)
        defer { probe.session.close() }
        let script = #"""
            [ -t 0 ] && [ -t 1 ] && [ -t 2 ] || exit 1
            [ "$TERM" = xterm-256color ] && [ "$COLORTERM" = truecolor ] || exit 2
            [ "$PWD" = /private/tmp ] && [ "$0" = sh ] || exit 3
            printf 'child' >/dev/tty || exit 4
            exit 127
            """#
        probe.session.launch(shellFixture(script).inheriting("/dev/null/absent"))
        try await probe.waitForEnd()
        #expect(probe.endings == [.exited(127)])
        let sample = probe.session.directorySample()
        #expect(
            sample == ShellDirectorySample(launch: "/private/tmp", current: nil, hasChild: false))
        #expect(probe.session.scrollbackExportData().starts(with: "child".utf8))
    }

    @Test
    func prismRejectsMissingProgramsAndEmbeddedNULBeforeRunningAShell() async throws {
        let missing = ShellLaunchPlan(
            executable: "/dev/null/missing", arguments: [], argumentZero: "missing",
            directory: "/private/tmp")
        let invalid = shellFixture("echo should-not-run\0; exit 7")
        for plan in [missing, invalid, shellFixture("echo wrong").startingIn("/private/tmp\0")] {
            let probe = ShellProbe(makeSession: startupSession)
            defer { probe.session.close() }
            probe.session.launch(plan)
            try await probe.waitForEnd()
            #expect(probe.endings == [.launchFailed])
            #expect(probe.session.directorySample().launch == nil)
            #expect(!probe.session.canLaunch && !probe.session.isRunning)
            #expect(probe.session.scrollbackExportData().allSatisfy { $0 == 10 })
        }
    }

    @Test
    func prismCloseEscalatesAgainstTheSameChildAndReapsItOnce() async throws {
        let probe = ShellProbe(makeSession: startupSession)
        let session = try #require(probe.session as? PrismSession)
        defer { session.close() }
        session.launch(shellFixture("trap '' TERM; echo armed; IFS= read -r line"))
        try await waitFor("the signal disposition") { session.terminal.string.contains("armed") }
        let pid = session.process.shellPid
        try #require(pid > 0)
        let done = try #require(session.close())
        #expect(session.close() == nil)
        #expect(!session.send([120]))
        try await probe.waitForEnd()
        #expect(probe.endings == [.exited(nil)])
        #expect(done() && session.process.shellPid == 0)
        #expect(waitpid(pid, nil, WNOHANG) == -1 && errno == ECHILD)
        #expect(session.process.foregroundJob() == nil)
        #expect(session.process.terminalControlBytesForPaste() == nil)
        var size = winsize()
        #expect(!session.process.updateWindowSize(&size))
        let writes = Mutex<[Bool]>([])
        session.process.write([120]) { success in writes.withLock { $0.append(success) } }
        #expect(writes.withLock { $0 } == [false])
    }

    @Test
    func prismSamplesNewPasteControlsBeforeAdmittingThePayload() async throws {
        let probe = ShellProbe(makeSession: startupSession)
        let session = try #require(probe.session as? PrismSession)
        defer { session.close() }
        session.launch(
            shellFixture(
                #"""
                /bin/stty -echo intr '^I' || exit 1
                printf first
                IFS= read -r one && [ "$one" = one ] || exit 2
                /bin/stty intr undef || exit 3
                printf second
                IFS= read -r two && [ "$two" = "$(printf 'a\tb')" ] || exit 4
                """#))
        try await waitFor("tab mapped to interrupt") { session.terminal.string.contains("first") }
        #expect(session.process.terminalControlBytesForPaste()?.contains(9) == true)
        #expect(!session.clipboard.paste("a\tb"))
        try #require(session.send(Array("one\r".utf8)))
        try await waitFor("tab accepted") { session.terminal.string.contains("second") }
        #expect(session.process.terminalControlBytesForPaste()?.contains(9) == false)
        try #require(session.clipboard.paste("a\tb"))
        try #require(session.send([13]))
        try await probe.waitForEnd()
        #expect(probe.endings == [.exited(0)])
    }
}

extension TerminalWindowTests {
    @Test
    func terminalLaunchReleasesAcquiredDescriptorsOnDuplicationFailure() {
        for failure in 1...3 {
            var attempt = 0
            var owned = [Int32]()
            let launch = TerminalLaunch.start(
                shellFixture("printf ran; read -r n"), environment: [], size: winsize()
            ) { descriptor in
                attempt += 1
                if failure == attempt {
                    if failure == 3 {
                        var source = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
                        #expect(poll(&source, 1, 250) == 0)
                    }
                    return -1
                }
                let copy = fcntl(descriptor, F_DUPFD_CLOEXEC, 128)
                owned.append(copy)
                return copy
            }
            #expect(launch == nil)
            #expect(attempt == failure)
            for fd in owned {
                #expect(fd >= 3)
                #expect(fcntl(fd, F_GETFD) == -1 && errno == EBADF)
            }
        }
    }
}

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func finalDrainFollowsTheBlockedReadAndPreservesExitStatus(expire: Bool) async throws {
        let process = TerminalProcess(drainTimeout: expire ? .seconds(0) : .seconds(10))
        defer { _ = process.terminate() }
        let held = DispatchSemaphore(value: 0)
        defer { held.signal() }
        let bytes = Mutex<[UInt8]>([])
        let endings = Mutex<[TerminalProcess.End]>([])
        // Darwin can hold the child in exit until the primary has read its final byte.
        // Pause delivery of that byte, then let the child exit with no pending writes.
        let script = "/bin/stty -echo; printf A; IFS= read -r line; exit 19"
        process.start(
            shellFixture(script), environment: [], size: winsize(),
            receive: { part in
                bytes.withLock { $0 += part }
                if part.first == 65 { _ = held.wait(timeout: .now() + 10) }
            }, finish: { end in endings.withLock { $0.append(end) } })
        try await waitFor("the first read to pause") { bytes.withLock { $0 } == [65] }
        process.write([13]) { success in #expect(success) }
        try await waitFor("the child to be reaped") { process.shellPid == 0 }
        #expect(process.running && endings.withLock { $0.isEmpty })
        #expect(process.foregroundSample().activity == .unknown)
        held.signal()
        try await waitFor("the terminal ending") { !endings.withLock { $0.isEmpty } }
        #expect(endings.withLock { $0 } == [.exited(19, timedOut: expire)])
        #expect(bytes.withLock { $0 } == [65])
        #expect(!process.running)
    }
}
