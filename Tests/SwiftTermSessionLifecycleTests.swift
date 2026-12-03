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
    func aNaturalExitAllowsRelaunchUntilTheSessionCloses() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        var exitCount = 0
        session.onEvent = { event in
            if case .exited = event { exitCount += 1 }
        }
        defer { session.close() }

        session.launch(shellFixture("exit 0"))
        try await waitFor("first shell exit") { exitCount == 1 }
        #expect(session.canLaunch)

        session.launch(waitingShell)
        try #require(session.isRunning)
        #expect(!session.canLaunch)
        session.close()
        session.close()
        try await waitFor("closed shell exit") { exitCount == 2 }
        #expect(!session.isRunning)
        #expect(!session.canLaunch)
        session.launch(waitingShell)
        #expect(!session.isRunning)
    }

    @Test
    func statusChangesExposeBlockedRecordsFromUnrecognizedApplications() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        var status: AgentStatus?
        session.onEvent = { [weak session] event in
            if case .programStatusesChanged = event { status = session?.agentStatuses.first }
        }
        defer { session.close() }
        session.launch(
            shellFixture(
                #"""
                printf '\033]7501;app=unrecognized-fixture:state=blocked:kind=question\033\\'
                IFS= read -r line
                """#))

        try await waitFor("program status notification") { status != nil }
        #expect(status?.application == "unrecognized-fixture")
        #expect(status?.isBlocked == true)
    }

    private var waitingShell: ShellLaunchPlan {
        shellFixture("IFS= read -r line")
    }
}
