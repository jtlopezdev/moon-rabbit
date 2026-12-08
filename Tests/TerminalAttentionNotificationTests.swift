import AppKit
import Testing
import UserNotifications

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func desktopAttentionRegistersItsNativeNotificationDelegate() {
        let system = UNUserNotificationCenter.current()
        let previous = system.delegate
        defer { system.delegate = previous }
        let center = TerminalNotificationCenter()
        center.registerForSystemResponses()
        _ = TerminalNotificationCenter()
        #expect(system.delegate === center)
    }

    @Test
    func foregroundAttentionDoesNotReplayAndCoalescedRearmAlertsOnce() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let probe = NotificationProbe()
        probe.active = true
        probe.install(in: app)
        let controller = try #require(app.delegate.controllers.first)
        let terminal = controller.terminal
        terminal.send(txt: "blocked\n")
        try await waitFor("foreground badge") { controller.window?.tab.accessoryView != nil }
        probe.active = false
        try await ProgramBadgeFixture.writeLine("notice-repeat-1", in: terminal)
        await drainTerminalCallbacks()
        #expect(probe.authorizationChecks == 0)

        terminal.send(txt: "notice-rearm\n")
        try await waitFor("new attention episode") { probe.posted.count == 1 }
        try await ProgramBadgeFixture.writeLine("notice-repeat-2", in: terminal)
        await drainTerminalCallbacks()
        #expect(probe.authorizationChecks == 1)
        #expect(probe.posted.map(\.content.title) == ["Needs Input"])
    }

    @Test
    func attentionClickSelectsItsNativeTabAndPane() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let probe = NotificationProbe()
        let center = probe.install(in: app)
        let first = try #require(app.delegate.controllers.first)
        let window = try #require(first.window)
        let original = first.terminal
        _ = try app.splitRight(in: first)
        try app.press("t", keyCode: 17, in: window)
        let other = try #require(app.delegate.controllers.last?.window)
        let group = try #require(window.tabGroup)
        try await waitFor("new tab selection") { group.selectedWindow === other }

        original.send(txt: "done-with-blocked-child\n")
        try await waitFor("both attention kinds") { probe.posted.count == 2 }
        #expect(Set(probe.posted.map(\.content.title)) == ["Needs Input", "Result Ready"])
        let request = try #require(probe.posted.first)
        let paneID = try #require(request.content.userInfo["paneID"] as? String)
        #expect(request.content.userInfo.count == 1)
        #expect(
            request.content.body.isEmpty && request.content.sound == nil && request.trigger == nil)
        center.receive(action: UNNotificationDismissActionIdentifier, paneID: paneID)
        center.receive(action: UNNotificationDefaultActionIdentifier, paneID: "invalid")
        #expect(group.selectedWindow === other)
        center.receive(action: UNNotificationDefaultActionIdentifier, paneID: paneID)
        #expect(group.selectedWindow === window && window.firstResponder === original)
    }

    @Test
    func attentionClickIsIgnoredWhileQuitConfirmationIsPending() async throws {
        let presenter = ClosePresenterFixture()
        let app = AppFixture(ProgramBadgeFixture.shell, closeConfirmation: presenter.confirmation)
        defer { app.close() }
        let probe = NotificationProbe()
        let center = probe.install(in: app)
        let source = try #require(app.delegate.controllers.first)
        let window = try #require(source.window)
        source.terminal.send(txt: "blocked\n")
        try await waitFor("the input notification") { probe.posted.count == 1 }
        let paneID = try #require(probe.posted.first?.content.userInfo["paneID"] as? String)
        try app.press("t", keyCode: 17, in: window)
        let other = try #require(app.delegate.controllers.last?.window)
        let group = try #require(window.tabGroup)
        try await waitFor("the other tab to be selected") { group.selectedWindow === other }
        try #require(app.delegate.requestTermination { _ in } == .terminateLater)
        #expect(other.attachedSheet == nil)

        center.receive(action: UNNotificationDefaultActionIdentifier, paneID: paneID)
        #expect(group.selectedWindow === other)
        try presenter.takeReply()(false)
        center.receive(action: UNNotificationDefaultActionIdentifier, paneID: paneID)
        #expect(group.selectedWindow === window)
    }

    @Test
    func clearingAttentionWithdrawsOnlyItsOwnNotification() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let probe = NotificationProbe()
        probe.install(in: app)
        let first = try #require(app.delegate.controllers.first)
        let terminal = first.terminal
        terminal.send(txt: "done-with-blocked-child\n")
        try await waitFor("both attention kinds") { probe.posted.count == 2 }
        let result = try #require(probe.posted.first { $0.content.title == "Result Ready" })
        let question = try #require(probe.posted.first { $0.content.title == "Needs Input" })
        try await ProgramBadgeFixture.writeLine("acknowledge-result", in: terminal)
        await drainTerminalCallbacks()
        #expect(probe.removed == [result.identifier])
        #expect(first.needsInput)
        terminal.send(txt: "clear-child\n")
        try await waitFor("cleared input request") { !first.needsInput }
        await drainTerminalCallbacks()
        #expect(probe.removed == [result.identifier, question.identifier])
    }

    @Test
    func exitedResultStillAlertsAndClosingItsPaneInvalidatesTheClick() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let probe = NotificationProbe()
        let center = probe.install(in: app)
        let first = try #require(app.delegate.controllers.first)
        let window = try #require(first.window)
        try app.press("t", keyCode: 17, in: window)
        let other = try #require(app.delegate.controllers.last?.window)
        first.terminal.send(txt: "done-then-exit\n")
        try await waitFor("the result from an exited child") {
            !first.terminal.process.running && probe.posted.count == 1
        }
        let request = try #require(probe.posted.first)
        #expect(request.content.title == "Result Ready")
        window.close()
        #expect(probe.removed == [request.identifier])
        center.receive(
            action: UNNotificationDefaultActionIdentifier,
            paneID: request.content.userInfo["paneID"] as? String)
        #expect(app.delegate.controllers.count == 1)
        #expect(app.delegate.controllers.first?.window === other)
    }

    @Test(arguments: [false, true])
    func lifecycleChangeDuringPostingWithdrawsTheLateAlert(quitting: Bool) async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        let probe = NotificationProbe()
        defer {
            probe.finishPost()
            app.close()
        }
        probe.holdPost = true
        probe.install(in: app)
        let controller = try #require(app.delegate.controllers.first)
        controller.terminal.send(txt: "done\n")
        try await waitFor("notification posting to suspend") { probe.postCompletion != nil }
        if quitting {
            app.delegate.applicationWillTerminate(
                Notification(name: NSApplication.willTerminateNotification))
        } else {
            app.delegate.applicationDidBecomeActive(
                Notification(name: NSApplication.didBecomeActiveNotification))
        }
        let removalsBeforePosting = quitting ? 1 : 0
        #expect(probe.removed.count == removalsBeforePosting)
        probe.finishPost()
        try await waitFor("late alert to be withdrawn") {
            probe.removed.count == removalsBeforePosting + 1
        }
        #expect(Set(probe.removed) == Set(probe.posted.map(\.identifier)))
    }
}

@MainActor
final class NotificationProbe {
    var active = false
    var holdPost = false
    private(set) var postCompletion: CheckedContinuation<Void, Never>?
    private(set) var authorizationChecks = 0
    private(set) var requested: [UNAuthorizationOptions] = []
    private(set) var posted: [UNNotificationRequest] = []
    private(set) var removed: [String] = []
    private let authorization: UNAuthorizationStatus
    private let permission: @MainActor () async throws -> Bool

    init(
        authorization: UNAuthorizationStatus = .authorized,
        permission: @escaping @MainActor () async throws -> Bool = { true }
    ) {
        self.authorization = authorization
        self.permission = permission
    }

    @discardableResult
    func install(in app: AppFixture) -> TerminalNotificationCenter {
        let center = TerminalNotificationCenter(
            system: .init(
                requestAuthorization: { [self] in
                    requested.append($0)
                    return try await permission()
                },
                authorizationStatus: { [self] in
                    authorizationChecks += 1
                    return authorization
                },
                add: add,
                remove: { [self] in removed.append(contentsOf: $0) }))
        app.delegate.installNotifications(using: center, isActive: { [self] in active })
        return center
    }

    func finishPost() {
        let completion = postCompletion
        postCompletion = nil
        completion?.resume()
    }

    private func add(_ request: UNNotificationRequest) async {
        if holdPost {
            await withCheckedContinuation { postCompletion = $0 }
        }
        posted.append(request)
    }
}
