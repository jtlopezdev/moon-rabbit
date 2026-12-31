import SwiftTerm
import UserNotifications

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func aTerminalReportFromAnInactiveSplitNotifiesWhileMoonRabbitIsActive() async throws {
        let app = AppFixture(sourceNotificationShell).scoped()
        let probe = NotificationProbe()
        probe.active = true
        let center = probe.install(in: app)
        let panes = try sourceNotificationSplit(in: app)
        try await panes.original.sendLine("titled", until: probe.posted.count == 1)
        let request = try #require(probe.posted.first)
        #expect(request.content.title == "Test runner")
        #expect(request.content.body == "The background split is ready")
        #expect(presentationOptions(for: request, through: center) == [.banner, .list])
        let paneID = request.content.userInfo["paneID"] as? String
        center.receive(action: UNNotificationDefaultActionIdentifier, paneID: paneID)
        #expect(panes.window.firstResponder === panes.original)
    }

    @Test(arguments: [false, true])
    func aBriefKeyWindowVisitLeavesTheProgramResultReady(visit: Bool) async throws {
        let session = CompositionSession(frame: TerminalWindow.defaultContentRect)
        let feedback = AttentionFeedback(AppFixture(.emptyScript) { _ in session }).scoped()
        let probe = feedback.probe
        probe.active = true
        probe.keyTab = nil
        _ = probe.hold(.authorizing)
        session.latestProgramStatuses = [ProgramStatus(id: "", state: .done, isAcknowledged: false)]
        session.onEvent?(.programStatusesChanged)
        session.onEvent?(.bell)
        session.onNotification?(try #require(TerminalNotificationMessage(title: "", body: "Ready")))
        try await waitFor("a suspended terminal message") { probe.authorizations.count == 1 }
        try checkWindowVisit(visit, in: feedback)

        probe.authorizations.releaseAll()
        try await waitFor("the message to resume") { probe.authorizations.resumed == 1 }
        await drainTerminalCallbacks()
        #expect(probe.authorizations.cancelled == 0 && probe.removed.isEmpty)
        #expect(probe.posted.map(\.content.body) == (visit ? [] : ["Ready"]))
        feedback.expectBadge("Result Ready", dock: nil)
        session.latestProgramStatuses = []
        session.onEvent?(.programStatusesChanged)
        feedback.expectBadge(visit ? nil : "Bell Rang", dock: nil)
    }

    private func checkWindowVisit(_ visit: Bool, in feedback: AttentionFeedback) throws {
        let controller = try #require(feedback.app.delegate.controllers.first)
        let pane = controller.activePane
        let window = try #require(controller.window)
        let token = try #require(pane.terminalNotificationToken)
        let episode = try #require(pane.attentionEpisodes[.resultReady])
        try #require(pane.hasUnreadBell)
        controller.windowDidBecomeMain(
            Notification(name: NSWindow.didBecomeMainNotification, object: window))
        #expect(pane.hasUnreadBell && pane.terminalNotificationToken == token)
        feedback.expectBadge("Result Ready", dock: nil)

        if visit {
            feedback.probe.keyTab = window
            controller.windowDidBecomeKey(
                Notification(name: NSWindow.didBecomeKeyNotification, object: window))
            #expect(!pane.hasUnreadBell && pane.terminalNotificationToken == nil)
            feedback.expectBadge("Result Ready", dock: nil)
            feedback.probe.keyTab = nil
            controller.windowDidResignKey(
                Notification(name: NSWindow.didResignKeyNotification, object: window))
        }
        // Both branches end with an active app and a non-key window.
        #expect(pane.hasUnreadBell == !visit)
        #expect(pane.terminalNotificationToken == (visit ? nil : token))
        #expect(pane.attentionEpisodes[.resultReady] == episode)
        feedback.expectBadge("Result Ready", dock: nil)
    }

    @Test(arguments: NotificationProbe.Phase.allCases)
    func visitingTheSourceInvalidatesMessages(during phase: NotificationProbe.Phase) async throws {
        let app = AppFixture(sourceNotificationShell).scoped()
        let probe = NotificationProbe()
        probe.active = true
        let center = probe.install(in: app)
        let panes = try sourceNotificationSplit(in: app)
        let gate = probe.hold(phase)
        try await panes.original.sendLine("titled", until: gate.count == 1)
        try #require(panes.window.makeFirstResponder(panes.original))
        try #require(panes.window.makeFirstResponder(panes.split))
        gate.releaseAll()
        if phase == .posting {
            try await eventually(probe.removed.count, equals: 1)
            let request = try #require(probe.posted.first)
            #expect(probe.removed == [request.identifier])
            #expect(presentationOptions(for: request, through: center).isEmpty)
        }
        // During authorization the next interval starts before the old request resumes.
        panes.original.send(txt: "one\n")
        try await eventually(probe.posted.contains { $0.content.body == "One result" })
        await drainTerminalCallbacks()
        #expect(
            probe.posted.dropFirst(phase == .posting ? 1 : 0).map(\.content.body) == ["One result"])
    }

    @Test
    func viewingANativeTabInvalidatesOnlyTheSelectedPanesOldPresentation() async throws {
        let app = AppFixture(sourceNotificationShell).scoped()
        let probe = NotificationProbe()
        probe.active = true
        let center = probe.install(in: app)
        let panes = try sourceNotificationSplit(in: app)
        let decoy = try #require(app.open(.newTab, in: panes.window).window)
        let group = try #require(decoy.tabGroup)
        try #require(group.selectedWindow === decoy)
        panes.original.send(txt: "titled\n")
        try await panes.split.sendLine("one", until: probe.posted.count == 2)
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
        let (controller, window) = try app.firstWindow()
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
}

private let sourceNotificationShell = shellFixture(
    #"""
    /bin/stty -echo || exit 1
    while IFS= read -r command; do
        case "$command" in
            titled) printf '\033]777;notify;Test runner;The background split is ready\007' ;;
            one) printf '\033]9;One result\007' ;;
        esac
    done
    """#)
