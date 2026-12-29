import AppKit
import AppKitTesting
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

@MainActor
final class SecureKeyboardFixture {
    let app: AppFixture
    let window: NSWindow
    let terminal: NSView
    let item: NSMenuItem
    private let probe: SecureKeyboardProbe

    var calls: [SecureKeyboardAction] { probe.calls }
    var result: OSStatus {
        get { probe.result }
        set { probe.result = newValue }
    }

    init() throws {
        let probe = SecureKeyboardProbe()
        let app = Self.openApp(probe: probe)
        do {
            let controller = try #require(app.delegate.controllers.first)
            controller.terminal.findPasteboard = app.findPasteboard
            window = try #require(controller.window)
            terminal = controller.terminalView
            item = try #require(
                app.application.mainMenu?.items.first?.submenu?.item(
                    withTitle: "Secure Keyboard Entry"))
        } catch {
            app.close()
            throw error
        }
        probe.keyWindow = window
        self.app = app
        self.probe = probe
    }

    private static func openApp(probe: SecureKeyboardProbe) -> AppFixture {
        let delegate = TerminalApplicationDelegate(
            launchPlan: ProgramBadgeFixture.shell, defaults: AppFixture.isolatedDefaults()
        ) { SwiftTermSession(frame: $0) }
        delegate.terminalAttention.isApplicationActive = { probe.active }
        delegate.terminalAttention.keyWindow = { probe.keyWindow }
        delegate.installSecureKeyboard(using: probe.apply)
        let app = AppFixture(unlaunched: delegate)
        app.finishLaunching()
        return app
    }

    func toggle() {
        guard let menu = item.menu else {
            Issue.record("Missing application menu")
            return
        }
        menu.performActionForItem(at: menu.index(of: item))
        updateMenu()
    }

    func updateMenu() { item.menu?.update() }

    func setActive(_ active: Bool) {
        probe.setActive(active, in: app.delegate)
    }
}

@MainActor
final class HostedSecureKeyboard {
    let app: HostedCommandWindow
    var window: NSWindow { app.window }
    var terminal: NSView { app.controller.terminalView }
    let item: NSMenuItem
    private let probe: SecureKeyboardProbe
    private let keyboard: TerminalSecureKeyboard

    var calls: [SecureKeyboardAction] { probe.calls }
    var result: OSStatus {
        get { probe.result }
        set { probe.result = newValue }
    }

    init() throws {
        let probe = SecureKeyboardProbe()
        self.probe = probe
        let app = try HostedCommandWindow(
            ProgramBadgeFixture.shell,
            configure: { delegate in
                delegate.terminalAttention.isApplicationActive = { probe.active }
                delegate.terminalAttention.keyWindow = { probe.keyWindow }
                delegate.installSecureKeyboard(using: probe.apply)
            })
        self.app = app
        probe.keyWindow = app.window
        do {
            keyboard = try #require(app.delegate.secureKeyboard)
            item = try #require(
                app.root.items.first?.submenu?.item(withTitle: "Secure Keyboard Entry"))
        } catch {
            app.close()
            throw error
        }
    }

    private func command() throws -> PreparedWindow.MenuItem {
        try app.prepared.menuItem(item, in: app.root, target: keyboard)
    }

    func toggle() throws {
        let toggle = try command()
        let count = calls.count
        try toggle.activate { calls.count == count + 1 || item.state != toggle.state }
        try updateMenu()
    }

    func updateMenu() throws {
        try #require(try command().enabled)
    }

    func setActive(_ active: Bool) {
        probe.setActive(active, in: app.delegate)
    }
}

@MainActor
private final class SecureKeyboardProbe {
    func setActive(_ active: Bool, in delegate: TerminalApplicationDelegate) {
        self.active = active
        if active {
            delegate.applicationDidBecomeActive(
                Notification(name: NSApplication.didBecomeActiveNotification))
        } else {
            delegate.applicationDidResignActive(
                Notification(name: NSApplication.didResignActiveNotification))
        }
    }

    var active = true
    weak var keyWindow: NSWindow?
    private(set) var calls: [SecureKeyboardAction] = []
    var result: OSStatus = 0

    func apply(_ action: SecureKeyboardAction) -> OSStatus {
        calls.append(action)
        return result
    }
}
