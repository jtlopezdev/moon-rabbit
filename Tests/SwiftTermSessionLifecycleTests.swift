import Darwin
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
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
        session.launch(
            shellFixture(
                #"""
                [ "$SSH_AUTH_SOCK" = "/tmp/fixture=agent socket" ] || exit 1
                [ "$LANG" = fr_FR.UTF-8 ] || exit 2
                [ "$LC_NUMERIC" = C ] || exit 3
                [ "$TERM" = xterm-256color ] || exit 4
                [ "$COLORTERM" = truecolor ] || exit 5
                """#))
        try await waitFor("child environment check") { status != nil }
        #expect(status == 0)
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
    func statusChangesExposeBlockedRecordsFromUnrecognizedApplications() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        var status: ProgramStatus?
        session.onEvent = { [weak session] event in
            if case .programStatusesChanged = event { status = session?.programStatuses.first }
        }
        defer { session.close() }
        session.launch(
            shellFixture(
                #"""
                printf '\033]7501;app=unrecognized-fixture:state=blocked:kind=question\033\\'
                IFS= read -r line
                """#))

        try await waitFor("program status notification") { status != nil }
        #expect(status?.state == .blocked)
        #expect(status?.needsInput == true)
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
            terminal.programStatusRecords.first?.state == .blocked
        }
        terminal.send(txt: "finish\n")
        try whileHoldingMainActor("zsh to retake the foreground") {
            terminal.process.foregroundProcessGroup() == shell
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
            printf '\033]7501;state=clear\007\033]7501;state=working:app=codex:progress=2\007'
            IFS= read -r command
            """#
        session.launch(shellFixture(script))
        terminal.send(txt: "start\n")
        try whileHoldingMainActor("the replacement Codex status to arrive") {
            terminal.programStatusRecords.first?.progress == 2
        }
        try await waitFor("the earlier turn's title to reach the UI") {
            deliveredTitle == "[ ! ] Action Required"
        }
        #expect(session.programStatuses.first?.state == .working)
    }

    @Test(arguments: [
        (#"\033]7501;state=done:app=codex\007"#, ProgramStatus.State.working),
        (#"\033]7501;state=clear\007"#, .working),
        (#"\033]7501;state=blocked:id=child\007\033]7501;state=clear\007"#, .working),
        (#"\033]133;A\007"#, .working),
        (#"\033]7501;state=blocked:id=child\007\033]7501;state=clear:id=child\007"#, .blocked),
    ])
    func pendingTitleRespectsProgramBoundaries(boundary: String, expected: ProgramStatus.State)
        throws
    {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        defer { session.close() }
        let terminal = try #require(session.view as? LocalProcessTerminalView)
        let script = #"""
            printf '\033]0;[ ! ] Action Required\007'
            printf '%b' "$1"
            printf '\033]7501;state=working:app=codex:progress=2\007'
            IFS= read -r command
            """#
        session.launch(
            ShellLaunchPlan(
                executable: "/bin/sh", arguments: ["-c", script, "sh", boundary],
                argumentZero: "sh", directory: "/private/tmp"))
        try whileHoldingMainActor("the next turn's working report") {
            terminal.programStatusRecords.first?.progress == 2
        }
        #expect(session.programStatuses.first?.state == expected)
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
            /bin/sh -c 'printf "\033]7501;state=working:app=codex:progress=2\007"; IFS= read -r command'
            """#
        session.launch(
            ShellLaunchPlan(
                executable: "/bin/bash", arguments: ["-c", script], argumentZero: "bash",
                directory: "/private/tmp"))
        try await waitFor("the first job's title") { deliveredTitle == "[ ! ] Action Required" }
        let titleGroup = try #require(terminal.process.foregroundProcessGroup())
        terminal.send(txt: "finish\n")
        try await waitFor("the second job's working report") {
            terminal.programStatusRecords.first?.progress == 2
        }
        let statusGroup = try #require(terminal.process.foregroundProcessGroup())
        #expect(titleGroup != statusGroup)
        #expect(session.programStatuses.first?.state == .working)
    }

    // PTY parsing runs independently while main-actor status callbacks wait.
    private func whileHoldingMainActor(_ description: String, until condition: () -> Bool) throws {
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
