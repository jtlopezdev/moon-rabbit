import Darwin
import SwiftTerm
import Synchronization
import Testing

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
        let terminal = LocalProcessTerminalView(frame: TerminalWindow.defaultContentRect)
        defer {
            terminal.terminate()
            _ = terminal.updateUiClosed()
        }
        let samples = Mutex(0)
        let attention = TerminalProgramAttention(terminal: terminal) {
            samples.withLock { $0 += 1 }
            return TerminalForegroundJob(shellPID: 10, shellGroup: 10, group: 11)
        }
        let script =
            #"printf '\033]7501;%s\007\033]7501;%s\007sampled\n' "$1" "$1"; IFS= read -r finish"#
        terminal.startProcess(executable: "/bin/sh", args: ["-c", script, "sh", report])
        try await waitFor("the child to report twice") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains("sampled")
        }
        #expect(attention.snapshot.program.statuses.map(\.state) == [state])
        #expect(samples.withLock { $0 } == expectedSamples)
    }

    @Test
    func shellReceivesParentLocaleAndAgentSocketWithLocalTerminalCapabilities() async throws {
        let session = SwiftTermSession(
            frame: TerminalWindow.defaultContentRect,
            parentEnvironment: [
                "SSH_AUTH_SOCK": "/tmp/fixture=agent socket", "LANG": "fr_FR.UTF-8",
                "LC_NUMERIC": "C", "TERM": "parent", "COLORTERM": "parent",
            ])
        defer { session.close() }
        var status: Int32?
        session.onEvent = { event in
            if case .exited(let code) = event { status = code }
        }
        session.launch(shellCapabilityFixture)
        try await waitFor("child environment check") { status != nil }
        #expect(status == 0)
    }

    private var shellCapabilityFixture: ShellLaunchPlan {
        shellFixture(
            #"""
            [ "$SSH_AUTH_SOCK" = "/tmp/fixture=agent socket" ] || exit 1
            [ "$LANG" = fr_FR.UTF-8 ] || exit 2
            [ "$LC_NUMERIC" = C ] || exit 3
            [ "$TERM" = xterm-256color ] || exit 4
            [ "$COLORTERM" = truecolor ] || exit 5
            /bin/stty -echo -icanon min 0 time 20 || exit 6
            # XTGETTCAP TN returns the terminal name as hexadecimal ASCII.
            expected=$(printf '\033P1+r544E=787465726D2D323536636F6C6F72\033\\')
            printf '\033P+q544E\033\\'
            actual=$(/bin/dd bs=1 count="${#expected}" 2>/dev/null)
            [ "$actual" = "$expected" ] || exit 7
            """#)
    }

    @Test
    func closingBeforeLaunchPermanentlyDisablesLaunch() {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        #expect(session.canLaunch)

        session.close()
        #expect(!session.canLaunch)
        session.launch(waitingShell)
        #expect(!session.isRunning)
    }

    @Test
    func aNaturalExitConsumesThePanesOnlyLaunch() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        var status: Int32?
        session.onEvent = { event in
            if case .exited(let code) = event { status = code }
        }
        defer { session.close() }

        session.launch(shellFixture("exit 0"))
        try await waitFor("the child to exit") { status == 0 }
        #expect(!session.canLaunch)
        session.launch(waitingShell)
        #expect(!session.isRunning)
    }

    @Test
    func closingARunningSessionTwiceDeliversOneExit() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        var exitCount = 0
        session.onEvent = { event in
            if case .exited = event { exitCount += 1 }
        }
        defer { session.close() }

        session.launch(waitingShell)
        try #require(session.isRunning)
        #expect(!session.canLaunch)
        session.close()
        session.close()
        try await waitFor("closed shell exit") { exitCount > 0 }
        #expect(exitCount == 1)
        #expect(!session.isRunning)
        #expect(!session.canLaunch)
    }

    @Test
    func clearsAJobThatExitsBeforeTheMainActorReceivesItsBlockedReport() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        let terminal = try #require(session.view as? LocalProcessTerminalView)
        session.launch(
            ShellLaunchPlan(
                executable: "/bin/zsh", arguments: ["-f", "-i"], argumentZero: "zsh",
                directory: "/private/tmp"))
        try await waitFor("stock zsh to show its prompt") {
            terminal.terminalInputStateSnapshot()?.bracketedPasteMode == true
        }
        let shell = terminal.process.shellPid
        terminal.send(
            txt: #"/bin/sh -c 'printf "\033]7501;state=blocked\007"; IFS= read -r line'"# + "\n")
        try whileHoldingMainActor("the foreground child to report blocked") {
            session.programStatuses.first?.state == .blocked
        }
        terminal.send(txt: "finish\n")
        try whileHoldingMainActor("zsh to retake the foreground") {
            terminal.process.foregroundJob()?.group == shell
        }
        try await waitFor("the exited child's blocked report to clear") {
            !session.programStatuses.contains(where: \.needsInput)
        }
    }

    @Test
    func lateCodexTitleDoesNotMarkAReplacementTurn() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        let terminal = try #require(session.view as? LocalProcessTerminalView)
        var deliveredTitle: String?
        session.onEvent = { event in
            if case .titleChanged(let title) = event { deliveredTitle = title }
        }
        let script = #"""
            IFS= read -r command || exit 1
            printf '\033]7501;state=working:app=codex\007\033]0;[ ! ] Action Required\007'
            printf '\033]7501;state=clear\007\033]7501;state=working:app=codex\007replacement parsed\n'
            IFS= read -r command
            """#
        session.launch(shellFixture(script))
        terminal.send(txt: "start\n")
        try whileHoldingMainActor("the replacement Codex status to arrive") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows)
                .contains { $0.contains("replacement parsed") }
        }
        try await waitFor("the earlier turn's title to reach the UI") {
            deliveredTitle == "[ ! ] Action Required"
        }
        #expect(session.programStatuses.first?.needsInput == false)
    }

    @Test(arguments: [
        (#"\033]7501;state=done:app=codex\007"#, false),
        (#"\033]7501;state=clear\007"#, false),
        (#"\033]7501;state=blocked:id=child\007\033]7501;state=clear\007"#, false),
        (#"\033]133;A\007"#, false),
        (#"\033]7501;state=blocked:id=child\007\033]7501;state=clear:id=child\007"#, true),
    ])
    func pendingTitleRespectsProgramBoundaries(boundary: String, needsInput: Bool) throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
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
        try whileHoldingMainActor("the next turn's working report") {
            session.programStatuses.first?.state == .working
        }
        #expect(session.programStatuses.first?.needsInput == needsInput)
        session.close()
        #expect(session.programStatuses.isEmpty)
    }

    @Test
    func departingForegroundJobCannotLeaveAttentionForTheNextJob() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        let terminal = try #require(session.view as? LocalProcessTerminalView)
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
        try await waitFor("the second job's working report") {
            session.programStatuses.first?.state == .working
        }
        let statusGroup = try #require(terminal.process.foregroundJob()?.group)
        #expect(titleGroup != statusGroup)
        #expect(session.programStatuses.first?.needsInput == false)
    }

    // PTY parsing runs independently while main-actor status callbacks wait.
    func whileHoldingMainActor(_ description: String, until condition: () -> Bool) throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition() {
            try #require(ContinuousClock.now < deadline, "Timed out waiting for \(description)")
            usleep(1_000)
        }
    }

    private var waitingShell: ShellLaunchPlan {
        shellFixture("IFS= read -r line")
    }
}
