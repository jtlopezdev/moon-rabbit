import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

@MainActor
struct AppFixture {
    let application = NSApplication.shared
    let delegate: TerminalApplicationDelegate
    private let previousMenu: NSMenu?
    private let previousWindowsMenu: NSMenu?

    init(
        _ plan: ShellLaunchPlan,
        closeConfirmation: TerminalCloseConfirmation = TerminalCloseConfirmation(),
        defaults: UserDefaults = AppFixture.isolatedDefaults(),
        makeSession: @escaping TerminalSessionFactory = { SwiftTermSession(frame: $0) }
    ) {
        #expect(
            !(application.delegate is TerminalApplicationDelegate), "Expected an isolated test host"
        )
        previousMenu = application.mainMenu
        previousWindowsMenu = application.windowsMenu
        delegate = TerminalApplicationDelegate(
            launchPlan: plan, closeConfirmation: closeConfirmation, defaults: defaults,
            makeSession: makeSession)
        delegate.applicationDidFinishLaunching(
            Notification(name: NSApplication.didFinishLaunchingNotification, object: application))
    }

    static func isolatedDefaults(suiteName: String = UUID().uuidString) -> UserDefaults {
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            preconditionFailure("Cannot create test defaults suite")
        }
        return defaults
    }

    func close() {
        for controller in delegate.controllers { controller.window?.close() }
        application.mainMenu = previousMenu
        application.windowsMenu = previousWindowsMenu
    }

    func press(
        _ key: String, keyCode: UInt16, in window: NSWindow,
        modifiers: NSEvent.ModifierFlags = .command
    ) throws {
        window.orderFrontRegardless()
        let ordered = application.orderedWindows
        try #require(
            ordered.contains(window),
            "Active app: \(application.isActive), visible: \(window.isVisible), ordered: \(ordered)"
        )
        let event = try keyEvent(key, keyCode: keyCode, in: window, modifiers: modifiers)
        try #require(application.mainMenu?.performKeyEquivalent(with: event) == true)
    }

    func type(
        _ key: String, keyCode: UInt16, in view: NSView, modifiers: NSEvent.ModifierFlags = []
    ) throws {
        let window = try #require(view.window)
        try #require(window.firstResponder === view)
        let event = try keyEvent(key, keyCode: keyCode, in: window, modifiers: modifiers)
        window.sendEvent(event)
    }

    func splitRight(in controller: TerminalWindowController) throws -> LocalProcessTerminalView {
        let window = try #require(controller.window)
        let original = controller.terminal
        try press("d", keyCode: 2, in: window)
        let split = controller.terminal
        try #require(split !== original)
        return split
    }

    private func keyEvent(
        _ key: String, keyCode: UInt16, in window: NSWindow, modifiers: NSEvent.ModifierFlags
    ) throws -> NSEvent {
        try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: key,
                charactersIgnoringModifiers: key, isARepeat: false, keyCode: keyCode))
    }
}
