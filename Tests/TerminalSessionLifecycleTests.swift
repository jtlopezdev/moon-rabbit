import Darwin
import Synchronization

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [
        ("state=blocked", ProgramStatus.State.blocked, 2),
        ("state=blocked:id=worker", .blocked, 2),
        ("state=working:app=codex", .working, 2),
        ("state=working:app=codex:id=worker", .working, 0),
        ("state=working:app=other", .working, 0),
        ("state=done:app=codex", .done, 0),
        ("state=idle:app=codex", .idle, 0),
        ("state=error:app=codex", .error, 0),
    ])
    func samplesForegroundForEachReportThatCanUseIt(
        report: String, state: ProgramStatus.State, expectedSamples: Int
    ) async throws {
        let session = PrismSession.child()
        session.launch(.waitingForInput)
        let samples = Mutex(0)
        let job = TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: .max)
        let read: @Sendable () -> TerminalForegroundJob? = {
            samples.withLock { $0 += 1 }
            return job
        }
        // Prism samples once per read. Check which reports use that sample by
        // polling the expired group immediately, before the next read.
        session.output.start(login: nil, read: read) { [weak session] in session?.deliver($0) }
        var observed = 0
        for _ in 0..<2 {
            session.receive("\u{1b}]7501;\(report)\u{7}")
            await drainTerminalCallbacks()
            try #require(session.programStatuses.map(\.state) == [state])
            _ = session.attention.poll()
            if session.programStatuses.isEmpty { observed += 1 }
        }
        #expect(observed == expectedSamples)
        #expect(samples.withLock { $0 } == 2)
    }

    @Test
    func shellReceivesParentLocaleAndAgentSocketWithLocalTerminalCapabilities() async throws {
        try await runShellProbe(
            shellCapabilityFixture,
            parentEnvironment: [
                "SSH_AUTH_SOCK": "/tmp/fixture=agent socket", "LANG": "fr_FR.UTF-8",
                "LC_NUMERIC": "C", "TERM": "parent", "COLORTERM": "parent",
            ])
    }

    @Test
    func clearsAJobThatExitsBeforeTheMainActorReceivesItsBlockedReport() async throws {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect).scoped()
        let terminal = try #require(session.view as? PrismTerminalView)
        session.launch(
            ShellLaunchPlan(
                executable: "/bin/zsh", arguments: ["-f", "-i"], argumentZero: "zsh",
                directory: "/private/tmp"))
        try await eventually(session.bracketedPaste)
        let recorder = TerminalEventRecorder(session)
        let shell = terminal.process.shellPid
        terminal.send(
            txt:
                #"/bin/sh -c 'printf "\033]7501;state=blocked\007reported:%s\n" yes; IFS= read -r line'"#
                + "\n")
        try whileHoldingMainActor("the foreground child to report blocked") {
            terminal.parsedText.contains("reported:yes")
        }
        terminal.send(txt: "finish\n")
        try whileHoldingMainActor("zsh to retake the foreground") {
            terminal.process.foregroundJob()?.group == shell
        }
        try await eventually(recorder.events == [.attention(true), .attention(false)])
        #expect(!session.programStatuses.contains { $0.needsInput })
    }

    @Test
    func lateCodexTitleDoesNotMarkAReplacementTurn() async throws {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect).scoped()
        let terminal = try #require(session.view as? PrismTerminalView)
        let recorder = TerminalEventRecorder(session)
        let script = #"""
            IFS= read -r command || exit 1
            printf '\033]7501;state=working:app=codex\007\033]0;[ ! ] Action Required\007'
            printf '\033]7501;state=clear\007\033]7501;state=working:app=codex\007replacement parsed\n'
            IFS= read -r command
            """#
        session.launch(shellFixture(script))
        terminal.send(txt: "start\n")
        try whileHoldingMainActor("the replacement Codex status to arrive") {
            terminal.parsedText.contains("replacement parsed")
        }
        try await eventually(
            recorder.events.count == 3 && session.programStatuses.first?.state == .working)
        #expect(
            recorder.events == [
                .title("[ ! ] Action Required"), .attention(true), .attention(false),
            ])
        #expect(session.programStatuses.first?.needsInput == false)
    }

    @Test(arguments: [
        (#"\033]7501;state=done:app=codex\007"#, false),
        (#"\033]7501;state=clear\007"#, false),
        (#"\033]7501;state=blocked:id=child\007\033]7501;state=clear\007"#, false),
        (#"\033]133;A\007"#, false),
        (#"\033]7501;state=blocked:id=child\007\033]7501;state=clear:id=child\007"#, true),
    ])
    func pendingTitleRespectsProgramBoundaries(boundary: String, needsInput: Bool) async throws {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect).scoped()
        let script = #"""
            printf '\033]0;[ ! ] Action Required\007'
            printf '%b' "$1"
            printf '\033]7501;state=working:app=codex\007'
            IFS= read -r command
            """#
        session.launch(
            ShellLaunchPlan(
                executable: "/bin/sh", arguments: ["-c", script, "sh", boundary],
                argumentZero: "sh", directory: "/private/tmp"))
        try await waitFor("the next turn's working report") {
            session.programStatuses.first?.state == .working
        }
        #expect(session.programStatuses.first?.needsInput == needsInput)
        session.close()
        #expect(session.programStatuses.isEmpty)
    }

    @Test
    func departingForegroundJobCannotLeaveAttentionForTheNextJob() async throws {
        let session = PrismSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        let terminal = try #require(session.view as? PrismTerminalView)
        var deliveredTitle: String?
        session.onEvent = { event in
            if case .titleChanged(let title) = event { deliveredTitle = title }
        }
        let script = #"""
            set -m
            /bin/sh -c 'printf "\033]0;[ ! ] Action Required\007"; IFS= read -r command'
            /bin/sh -c 'printf "\033]7501;state=working:app=codex\007"; IFS= read -r command'
            """#
        session.launch(
            ShellLaunchPlan(
                executable: "/bin/bash", arguments: ["-c", script], argumentZero: "bash",
                directory: "/private/tmp"))
        try await waitFor("the first job's title") { deliveredTitle == "[ ! ] Action Required" }
        let titleGroup = try #require(terminal.process.foregroundJob()?.group)
        terminal.send(txt: "finish\n")
        try await eventually(session.programStatuses.first?.state, equals: .working)
        let statusGroup = try #require(terminal.process.foregroundJob()?.group)
        #expect(titleGroup != statusGroup)
        #expect(session.programStatuses.first?.needsInput == false)
    }
}

private let shellCapabilityFixture = shellFixture(
    #"""
    [ "$SSH_AUTH_SOCK" = "/tmp/fixture=agent socket" ] || exit 1
    [ "$LANG" = fr_FR.UTF-8 ] || exit 2
    [ "$LC_NUMERIC" = C ] || exit 3
    [ "$TERM" = xterm-256color ] || exit 4
    [ "$COLORTERM" = truecolor ] || exit 5
    /bin/stty -echo -icanon min 0 time 20 || exit 6
    # Unsupported DCS must not leak into the following device attributes reply.
    expected=$(printf '\033[?1;2c')
    printf '\033P+q544E\033\\\033[c'
    actual=$(/bin/dd bs=1 count="${#expected}" 2>/dev/null)
    [ "$actual" = "$expected" ] || exit 7
    """#)

// PTY parsing runs independently while main-actor status callbacks wait.
@MainActor
func whileHoldingMainActor(_ description: String, until condition: () -> Bool) throws {
    let deadline = ContinuousClock.now + .seconds(2)
    while !condition() {
        try #require(ContinuousClock.now < deadline, "Timed out waiting for \(description)")
        usleep(1_000)
    }
}
