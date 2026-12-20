import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func aboutMoonRabbitShowsPublicReleaseInformation() throws {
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
        let version = try #require(
            Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
        let build = try #require(Bundle.main.infoDictionary?["CFBundleVersion"] as? String)
        #expect(textValues(in: content).contains { $0.contains("\(version) (\(build))") })
        try expectReleaseCredits(in: content, revision: revision)
    }

    private func expectReleaseCredits(in content: NSView, revision: String) throws {
        let credits = try #require(textView(containing: "Source revision", in: content))
        let link = try #require(
            credits.accessibilityChildren()?.compactMap { $0 as? any NSAccessibilityProtocol }
                .first { $0.accessibilityRole() == .link })
        #expect(link.accessibilityLabel() == "Release Notes & Downloads")
        #expect(
            link.accessibilityURL()
                == URL(string: "https://github.com/jtlopezdev/moon-rabbit/releases")
        )
        #expect(credits.string.contains("© 2026 James Lopez · GPL-3.0-or-later"))
        #expect(credits.string.contains("Moon Prism terminal · SwiftTerm PTY"))
        #expect(credits.string.hasSuffix("Source revision\n\(revision)"))
        #expect(credits.isSelectable)
    }

    private func textView(containing text: String, in view: NSView) -> NSTextView? {
        if let textView = view as? NSTextView, textView.string.contains(text) { return textView }
        return view.subviews.lazy.compactMap { textView(containing: text, in: $0) }.first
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
        let controller = try #require(app.delegate.controllers.first)
        let terminal = controller.terminal
        let window = try #require(controller.window)
        try await ProgramBadgeFixture.writeLine("ready", in: terminal)
        try app.type("o", keyCode: UInt16(kVK_ANSI_O), in: terminal)
        try requestDesktopNotifications(in: app)
        try await dismissPermissionResult(error: requestFails ? error : nil, in: window)
        #expect(window.firstResponder === terminal)
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
        try app.type("k", keyCode: UInt16(kVK_ANSI_K), in: terminal)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: terminal)
        try await ProgramBadgeFixture.expectReplies(["ready", "ok"], in: terminal)
    }

    private func dismissPermissionResult(error: CocoaError?, in window: NSWindow) async throws {
        try await waitFor("the permission result sheet") { window.attachedSheet?.isVisible == true }
        let sheet = try #require(window.attachedSheet)
        defer { if window.attachedSheet === sheet { window.endSheet(sheet) } }
        let content = try #require(sheet.contentView)
        let expected =
            if let error {
                ["Couldn’t Enable Desktop Notifications", error.localizedDescription]
            } else {
                [
                    "Desktop Notifications Are Off",
                    "Allow Moon Rabbit in System Settings > Notifications.",
                ]
            }
        #expect(expected.allSatisfy(textValues(in: content).contains))
        #expect(expected.allSatisfy(staticTextValues(in: sheet).contains))
        let button = try accessibleAlertButton("OK", in: content)
        #expect(sheet.defaultButtonCell?.controlView === button)
        button.performClick(nil)
        try await waitFor("OK to dismiss the permission result") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
        #expect(window.attachedSheet == nil)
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
final class AppModalAlertProbe {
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
