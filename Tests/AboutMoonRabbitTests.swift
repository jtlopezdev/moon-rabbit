import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func aboutMoonRabbitShowsTheAppBuildRevision() throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let menus = try #require(app.application.mainMenu)
        let applicationMenu = try #require(menus.items.first?.submenu)
        let item = try #require(applicationMenu.item(withTitle: "About Moon Rabbit"))
        let windows = app.application.windows
        applicationMenu.performActionForItem(at: applicationMenu.index(of: item))
        let panel = try #require(
            app.application.windows.first { $0.isVisible && !windows.contains($0) })
        defer { panel.orderOut(nil) }

        let resource = try #require(
            Bundle.main.url(forResource: "MoonRabbitBuildRevision", withExtension: "txt"))
        let revision = try String(contentsOf: resource, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let content = try #require(panel.contentView)
        #expect(textValues(in: content).contains { $0.contains("Source revision \(revision)") })
    }

    @Test
    func desktopAttentionOffersAnExplicitOptIn() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let probe = NotificationProbe(authorization: .notDetermined)
        probe.install(in: app)
        let controller = try #require(app.delegate.controllers.first)
        controller.terminal.send(txt: "blocked\n")
        try await waitFor("background alert to check permission") { probe.authorizationChecks == 1 }
        await drainTerminalCallbacks()
        #expect(probe.posted.isEmpty)
        #expect(probe.requested.isEmpty)
        try requestDesktopNotifications(in: app)
        try requestDesktopNotifications(in: app)
        try await waitFor("the explicit authorization request") { !probe.requested.isEmpty }
        await drainTerminalCallbacks()
        #expect(probe.requested == [[.alert]])
        #expect(controller.window?.attachedSheet == nil)
    }

    @Test(arguments: [false, true])
    func desktopNotificationPermissionExplainsUnsuccessfulRequests(requestFails: Bool) async throws
    {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let error = CocoaError(.featureUnsupported)
        let probe = NotificationProbe {
            if requestFails { throw error }
            return false
        }
        probe.install(in: app)
        let window = try #require(app.delegate.controllers.first?.window)
        try requestDesktopNotifications(in: app)
        try await waitFor("the permission result sheet") { window.attachedSheet != nil }
        let sheet = try #require(window.attachedSheet)
        defer { window.endSheet(sheet) }
        let content = try #require(sheet.contentView)
        let expected =
            requestFails
            ? ["Couldn’t Enable Desktop Notifications", error.localizedDescription]
            : [
                "Desktop Notifications Are Off",
                "Allow Moon Rabbit in System Settings > Notifications.",
            ]
        let labels = textValues(in: content)
        #expect(expected.allSatisfy(labels.contains))
    }

    @Test(arguments: [false, true])
    func lateNotificationPermissionDenialRespectsQuit(quitConfirmed: Bool) async throws {
        let app = AppFixture(
            ProgramBadgeFixture.shell, closeConfirmation: TerminalCloseConfirmation { _, _, _ in })
        var pending: CheckedContinuation<Bool, Never>?
        defer {
            pending?.resume(returning: false)
            app.close()
        }
        var responded = false
        let probe = NotificationProbe {
            let granted = await withCheckedContinuation { pending = $0 }
            responded = true
            return granted
        }
        probe.install(in: app)
        let window = try #require(app.delegate.controllers.first?.window)
        try requestDesktopNotifications(in: app)
        try await waitFor("notification authorization to suspend") { pending != nil }
        try await simulateQuit(in: app, confirmed: quitConfirmed)
        let reply = try #require(pending)
        pending = nil
        reply.resume(returning: false)
        try await waitFor("the late system response") { responded }
        await drainTerminalCallbacks()
        #expect(window.attachedSheet == nil)
    }

    private func simulateQuit(in app: AppFixture, confirmed: Bool) async throws {
        if confirmed {
            app.delegate.applicationWillTerminate(
                Notification(name: NSApplication.willTerminateNotification))
            return
        }
        let controller = try #require(app.delegate.controllers.first)
        controller.terminal.send(txt: "blocked\n")
        try await waitFor("attention that requires quit confirmation") { controller.needsInput }
        try #require(app.delegate.requestTermination { _ in } == .terminateLater)
    }

    @Test
    func permissionFailureShowsAnAppAlertAfterTheOnlyWindowIsMinimized() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        let error = CocoaError(.featureUnsupported)
        var pending: CheckedContinuation<Bool, any Error>?
        defer {
            pending?.resume(throwing: error)
            app.close()
        }
        let probe = NotificationProbe { try await withCheckedThrowingContinuation { pending = $0 } }
        probe.install(in: app)
        let window = try #require(app.delegate.controllers.first?.window)
        try requestDesktopNotifications(in: app)
        try await waitFor("notification authorization to suspend") { pending != nil }
        window.miniaturize(nil)
        try await waitFor("the only terminal window to minimize") { window.isMiniaturized }

        let alert = AppModalAlertProbe()
        let timer = Timer(timeInterval: 0, repeats: false) { _ in
            MainActor.assumeIsolated { alert.inspectAndDismiss() }
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        defer { timer.invalidate() }
        let reply = try #require(pending)
        pending = nil
        reply.resume(throwing: error)
        try await expectPermissionAlert(alert, detail: error.localizedDescription, window: window)
    }

    private func expectPermissionAlert(
        _ alert: AppModalAlertProbe, detail: String, window: NSWindow
    )
        async throws
    {
        try await waitFor("app-level permission feedback") { alert.labels != nil }
        let labels = try #require(alert.labels)
        #expect(labels.contains("Couldn’t Enable Desktop Notifications"))
        #expect(labels.contains(detail))
        #expect(window.isMiniaturized)
    }

    private func requestDesktopNotifications(in app: AppFixture) throws {
        let menu = try #require(app.application.mainMenu?.items.first?.submenu)
        let item = try #require(menu.item(withTitle: "Enable Desktop Notifications…"))
        #expect(item.target === app.delegate)
        menu.performActionForItem(at: menu.index(of: item))
    }
}

@MainActor
private final class AppModalAlertProbe {
    private(set) var labels: [String]?

    func inspectAndDismiss() {
        let application = NSApplication.shared
        guard let modal = application.modalWindow else { return }
        labels = modal.contentView.map(textValues(in:))
        let button = modal.defaultButtonCell?.controlView as? NSButton
        #expect(button?.title == "OK")
        if let button {
            button.performClick(nil)
        } else {
            application.abortModal()
        }
    }
}
