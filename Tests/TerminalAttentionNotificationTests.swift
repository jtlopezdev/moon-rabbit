import AppKit
import Testing
import UserNotifications

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func startupInstallsApplicationServicesBeforeRunningTheEventLoop() throws {
        let app = NSApplication.shared
        let previous = app.delegate
        let center = UNUserNotificationCenter.current()
        let system = center.delegate
        let suite = UUID().uuidString
        let defaults = AppFixture.isolatedDefaults(suiteName: suite)
        defer {
            app.delegate = previous
            center.delegate = system
            defaults.removePersistentDomain(forName: suite)
        }
        let delegate = MoonRabbit.startupDelegate(defaults: defaults, legacyDomain: suite)
        var calls = 0
        MoonRabbit.run(app, with: delegate) {
            calls += 1
            #expect(app.delegate === delegate)
            #expect(center.delegate is TerminalNotificationCenter)
            #expect(delegate.notifications != nil && delegate.secureKeyboard != nil)
            #expect(delegate.controllers.isEmpty)
        }
        #expect(calls == 1)
    }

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
        let app = AppFixture(ProgramBadgeFixture.shell.startingIn("/private/var"))
        defer { app.close() }
        let probe = NotificationProbe()
        let center = probe.install(in: app)
        let first = try #require(app.delegate.controllers.first)
        let window = try #require(first.window)
        let original = first.terminal
        try await prepareSplitNotificationSource(in: first, app: app)
        try app.press("t", keyCode: 17, in: window)
        let other = try #require(app.delegate.controllers.last?.window)
        let group = try #require(window.tabGroup)
        try await waitFor("new tab selection") { group.selectedWindow === other }

        original.send(txt: "done-with-blocked-child\n")
        try await waitFor("both attention kinds") { probe.posted.count == 2 }
        #expect(Set(probe.posted.map(\.content.title)) == ["Needs Input", "Result Ready"])
        let request = try #require(probe.posted.first)
        let paneID = try #require(request.content.userInfo["paneID"] as? String)
        expectBackgroundProgramNotice(request, through: center)
        center.receive(action: UNNotificationDismissActionIdentifier, paneID: paneID)
        center.receive(action: UNNotificationDefaultActionIdentifier, paneID: "invalid")
        #expect(group.selectedWindow === other)
        center.receive(action: UNNotificationDefaultActionIdentifier, paneID: paneID)
        #expect(group.selectedWindow === window && window.firstResponder === original)
    }

    private func prepareSplitNotificationSource(
        in controller: TerminalWindowController, app: AppFixture
    ) async throws {
        // Await the shell after it has changed to its launch directory, before Split samples it.
        try await ProgramBadgeFixture.writeLine(
            "notification-source-ready", in: controller.terminal)
        let companion = try app.splitRight(in: controller)
        companion.send(txt: "codex-answer\n")
        try await waitFor("the companion pane title") {
            controller.window?.title == "Fixture answered"
        }
    }

    private func expectBackgroundProgramNotice(
        _ request: UNNotificationRequest, through center: TerminalNotificationCenter
    ) {
        #expect(request.content.userInfo.count == 1)
        let source = TerminalNotice.terminalMessageSource(in: request.content.userInfo)
        #expect(center.presentationOptions(for: source).isEmpty)
        #expect(request.content.body == "var · Left pane")
        #expect(request.content.sound == nil && request.trigger == nil)
    }

    @Test
    func backgroundAttentionPrefersTheCustomTabName() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let probe = NotificationProbe()
        probe.install(in: app)
        let controller = try #require(app.delegate.controllers.first)
        controller.terminalWindow?.setCustomTabTitle("Release notes")
        controller.terminal.send(txt: "done\n")
        try await waitFor("a named result notification") { probe.posted.count == 1 }
        #expect(probe.posted.first?.content.body == "Release notes")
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
        #expect(result.identifier != question.identifier)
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
            probe.posts.releaseAll()
            app.close()
        }
        probe.posts.isHolding = true
        probe.install(in: app)
        let controller = try #require(app.delegate.controllers.first)
        controller.terminal.send(txt: "done\n")
        try await waitFor("notification posting to suspend") { probe.posts.count == 1 }
        if quitting {
            app.delegate.applicationWillTerminate(
                Notification(name: NSApplication.willTerminateNotification))
        } else {
            app.delegate.applicationDidBecomeActive(
                Notification(name: NSApplication.didBecomeActiveNotification))
        }
        let removalsBeforePosting = quitting ? 1 : 0
        #expect(probe.removed.count == removalsBeforePosting)
        probe.posts.releaseAll()
        try await waitFor("late alert to be withdrawn") {
            probe.removed.count == removalsBeforePosting + 1
        }
        #expect(Set(probe.removed) == Set(probe.posted.map(\.identifier)))
    }
}
