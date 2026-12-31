import SwiftTerm
import UserNotifications

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func terminalReportsPostTheirContentAndReturnToTheEmittingPane() async throws {
        let app = AppFixture(terminalNotificationShell).scoped()
        let probe = NotificationProbe()
        let center = probe.install(in: app)
        let controller = try #require(app.delegate.controllers.first)
        let source = controller.terminal
        let window = try #require(controller.window)
        _ = try app.splitRight(in: controller)
        let other = try #require(app.open(.newTab, in: window).window)
        let group = try #require(window.tabGroup)
        try await waitFor("the other tab to be selected") { group.selectedWindow === other }

        try await source.sendLine("reports", until: probe.posted.count >= 3)
        #expect(probe.posted.count == 3)
        #expect(probe.posted.count { $0.content.body == "Build complete; café" } == 2)
        let titled = try #require(probe.posted.first { $0.content.title == "Test runner" })
        #expect(titled.content.body == "All tests passed; no retries")
        #expect(Set(probe.posted.map(\.identifier)).count == 3)
        #expect(window.tab.accessoryView == nil && !controller.needsInput)
        center.receive(
            action: UNNotificationDefaultActionIdentifier,
            paneID: titled.content.userInfo["paneID"] as? String)
        #expect(group.selectedWindow === window && window.firstResponder === source)
    }

    @Test
    func onlyValidReportsPostIncludingTheShellsFinalOutput() async throws {
        let app = try HostedCommandWindow(terminalNotificationShell).scoped()
        let probe = NotificationProbe(in: app.delegate)
        let controller = app.controller
        controller.terminal.send(txt: "mixed\n")
        try await eventually(probe.posted.contains { $0.content.body == "Finished reporting" })
        await drainTerminalCallbacks()
        #expect(probe.authorizationChecks == 1)
        #expect(probe.posted.map(\.content.body) == ["Finished reporting"])
        controller.terminal.send(txt: "finish\n")
        try await eventually(!controller.terminal.process.running && probe.posted.count == 2)
        #expect(probe.posted.map(\.content.body) == ["Finished reporting", "Final output"])
    }

    @Test(arguments: NotificationProbe.Phase.allCases, [false, true])
    func closingPaneInvalidatesMessages(during phase: NotificationProbe.Phase, quitting: Bool)
        async throws
    {
        let app = try HostedCommandWindow(terminalNotificationShell).scoped()
        let probe = NotificationProbe(in: app.delegate)
        try await probe.interrupt("one", in: app.controller.terminal, during: phase, immediate: 1) {
            if quitting {
                app.delegate.applicationWillTerminate(
                    Notification(name: NSApplication.willTerminateNotification))
            } else {
                app.controller.window?.close()
            }
        }
    }

    @Test
    func aDeniedTerminalReportNeverPromptsOrPosts() async throws {
        let app = try HostedCommandWindow(terminalNotificationShell).scoped()
        let probe = NotificationProbe(in: app.delegate, authorization: .denied)
        try await app.controller.terminal.sendLine("one", until: probe.authorizationChecks == 1)
        await drainTerminalCallbacks()
        #expect(probe.requested.isEmpty && probe.posted.isEmpty)
    }

    @Test
    func aForegroundTerminalReportDoesNotReplayInTheBackground() async throws {
        let sessions = CompositionSessions()
        let app = try HostedCommandWindow(terminalNotificationShell, makeSession: sessions.make)
            .scoped()
        let session = try #require(sessions.created.first)
        let probe = NotificationProbe(in: app.delegate, active: true)
        let message = try #require(
            TerminalNotificationMessage.decode(code: 9, payload: Array("Done".utf8)))
        let notify = try #require(session.onNotification)
        notify(message)
        probe.active = false
        await drainTerminalCallbacks()
        #expect(probe.authorizationChecks == 0 && probe.posted.isEmpty)
        notify(message)
        try await waitFor("a new background report") { probe.posted.count == 1 }
        #expect(probe.posted.first?.content.body == "Done")
    }
}

private let terminalNotificationShell = shellFixture(
    #"""
    /bin/stty -echo || exit 1
    while IFS= read -r input; do
        case "$input" in
            reports)
                printf '\033]9;Build complete; café\007'
                printf '\033]777;notify;Test runner;All tests passed; no retries\033\\'
                printf '\033]9;Build complete; café\033\\' ;;
            mixed)
                printf '\033]9;4;1;50\007\033]9;4\007\033]9;9;/tmp\007'
                printf '\033]9;5\007\033]9;10\007\033]9;12\007'
                printf '\033]777;other;title;body\007\033]777;notify;missing-body\007'
                printf '\033]777;notify; ; \007\033]9;Finished reporting\007' ;;
            one) printf '\033]9;One result\007' ;;
            finish) printf '\033]9;Final output\007'; exit 0 ;;
        esac
    done
    """#)
