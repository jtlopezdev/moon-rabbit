import AppKit
import SwiftTerm
import Testing
import UserNotifications

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func aTerminalReportFromAnInactiveSplitNotifiesWhileMoonRabbitIsActive() async throws {
        let app = AppFixture(sourceNotificationShell)
        defer { app.close() }
        let probe = NotificationProbe()
        probe.active = true
        let center = probe.install(in: app)
        let panes = try sourceNotificationSplit(in: app)
        panes.original.send(txt: "titled\n")
        try await waitFor("the report from the inactive split") { probe.posted.count == 1 }
        let request = try #require(probe.posted.first)
        #expect(request.content.title == "Test runner")
        #expect(request.content.body == "The background split is ready")
        #expect(presentationOptions(for: request, through: center) == [.banner, .list])
        let paneID = request.content.userInfo["paneID"] as? String
        center.receive(action: UNNotificationDefaultActionIdentifier, paneID: paneID)
        #expect(panes.window.firstResponder === panes.original)
    }

    @Test
    func visitingTheSourceWhileAuthorizationIsPendingDiscardsTheOldReport() async throws {
        let app = AppFixture(sourceNotificationShell)
        let probe = NotificationProbe()
        defer {
            probe.finishAuthorization()
            app.close()
        }
        probe.active = true
        probe.holdAuthorization = true
        probe.install(in: app)
        let panes = try sourceNotificationSplit(in: app)
        panes.original.send(txt: "titled\n")
        try await waitFor("authorization to suspend for the hidden pane") {
            probe.authorizationCompletion != nil
        }
        try #require(panes.window.makeFirstResponder(panes.original))
        try #require(panes.window.makeFirstResponder(panes.split))
        probe.holdAuthorization = false
        probe.finishAuthorization()
        panes.original.send(txt: "one\n")
        try await waitFor("a report from the new hidden interval") {
            probe.posted.contains { $0.content.body == "One result" }
        }
        await drainTerminalCallbacks()
        #expect(probe.posted.map(\.content.body) == ["One result"])
    }

    @Test
    func visitingTheSourceWhileSystemPostingIsPendingWithdrawsTheLateReport() async throws {
        let app = AppFixture(sourceNotificationShell)
        let probe = NotificationProbe()
        defer {
            probe.finishPost()
            app.close()
        }
        probe.active = true
        probe.holdPost = true
        let center = probe.install(in: app)
        let panes = try sourceNotificationSplit(in: app)
        panes.original.send(txt: "titled\n")
        try await waitFor("the system post to suspend for the hidden pane") {
            probe.postCompletion != nil
        }
        try #require(panes.window.makeFirstResponder(panes.original))
        try #require(panes.window.makeFirstResponder(panes.split))
        probe.finishPost()
        try await waitFor("the late terminal report to be withdrawn") { probe.removed.count == 1 }
        let request = try #require(probe.posted.first)
        #expect(probe.removed == [request.identifier])
        #expect(presentationOptions(for: request, through: center).isEmpty)
    }

    @Test
    func viewingANativeTabInvalidatesOnlyTheSelectedPanesOldPresentation() async throws {
        let app = AppFixture(sourceNotificationShell)
        defer { app.close() }
        let probe = NotificationProbe()
        probe.active = true
        let center = probe.install(in: app)
        let panes = try sourceNotificationSplit(in: app)
        try app.press("t", keyCode: 17, in: panes.window)
        let decoy = try #require(app.delegate.controllers.last?.window)
        let group = try #require(decoy.tabGroup)
        try #require(group.selectedWindow === decoy)
        panes.original.send(txt: "titled\n")
        panes.split.send(txt: "one\n")
        try await waitFor("both reports from the inactive tab") { probe.posted.count == 2 }
        let split = try #require(probe.posted.first { $0.content.body == "One result" })
        let original = try #require(probe.posted.first { $0.content.title == "Test runner" })
        #expect(presentationOptions(for: split, through: center) == [.banner, .list])
        #expect(presentationOptions(for: original, through: center) == [.banner, .list])

        try await app.selectOtherNativeTab(panes.window)
        try await app.selectOtherNativeTab(decoy)
        #expect(presentationOptions(for: split, through: center).isEmpty)
        #expect(presentationOptions(for: original, through: center) == [.banner, .list])
        #expect(probe.removed.isEmpty)
    }

    private func sourceNotificationSplit(in app: AppFixture) throws -> (
        window: NSWindow, original: LocalProcessTerminalView, split: LocalProcessTerminalView
    ) {
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let original = controller.terminal
        let split = try app.splitRight(in: controller)
        try #require(window.firstResponder === split)
        return (window, original, split)
    }

    private func presentationOptions(
        for request: UNNotificationRequest, through center: TerminalNotificationCenter
    ) -> UNNotificationPresentationOptions {
        center.presentationOptions(
            for: TerminalNotice.terminalMessageSource(in: request.content.userInfo))
    }

    private var sourceNotificationShell: ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty -echo || exit 1
            while IFS= read -r command; do
                case "$command" in
                    titled) printf '\033]777;notify;Test runner;The background split is ready\007' ;;
                    one) printf '\033]9;One result\007' ;;
                esac
            done
            """#)
    }
}
