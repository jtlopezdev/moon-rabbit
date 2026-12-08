import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

@MainActor
func textValues(in view: NSView) -> [String] {
    let own = (view as? NSTextField)?.stringValue ?? (view as? NSTextView)?.string
    return [own].compactMap { $0 } + view.subviews.flatMap(textValues)
}

@MainActor
func alertButton(_ title: String, in view: NSView) -> NSButton? {
    if let button = view as? NSButton, button.title == title { return button }
    return view.subviews.lazy.compactMap { alertButton(title, in: $0) }.first
}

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
        directoryTitlePolling: TerminalDirectoryTitlePolling = .init(),
        makeSession: @escaping TerminalSessionFactory = { SwiftTermSession(frame: $0) }
    ) {
        self.init(
            unlaunched: TerminalApplicationDelegate(
                launchPlan: plan, closeConfirmation: closeConfirmation, defaults: defaults,
                directoryTitlePolling: directoryTitlePolling, makeSession: makeSession))
        finishLaunching()
    }

    init(unlaunched delegate: TerminalApplicationDelegate) {
        #expect(
            !(application.delegate is TerminalApplicationDelegate), "Expected an isolated test host"
        )
        previousMenu = application.mainMenu
        previousWindowsMenu = application.windowsMenu
        self.delegate = delegate
    }

    func finishLaunching() {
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
        _ key: String, keyCode: UInt16, in view: NSView, modifiers: NSEvent.ModifierFlags = [],
        eventType: NSEvent.EventType = .keyDown
    ) throws {
        let window = try #require(view.window)
        try #require(window.firstResponder === view)
        let event = try keyEvent(
            key, keyCode: keyCode, in: window, modifiers: modifiers, eventType: eventType)
        window.sendEvent(event)
    }

    func selectOtherNativeTab(_ target: NSWindow) async throws {
        let group = try #require(target.tabGroup)
        try #require(group.windows.count == 2)
        let selected = try #require(group.selectedWindow)
        try #require(selected !== target)
        let root = try #require(selected.contentView?.superview)
        let title = target.tab.title ?? target.title
        let controls = unselectedTabControls(in: root, titled: title)
        try #require(controls.count == 1, "Expected one unselected native tab")
        let control = try #require(controls.first)
        try #require(control.accessibilityPerformPress())
        try await waitFor("native tab activation to select \(title)") {
            group.selectedWindow === target
        }
    }

    private func unselectedTabControls(in view: NSView, titled title: String) -> [NSView] {
        if view.accessibilityRole() == .radioButton, view.accessibilityTitle() == title,
            let value = view.accessibilityValue() as? NSNumber, !value.boolValue
        {
            return [view]
        }
        return view.subviews.flatMap { unselectedTabControls(in: $0, titled: title) }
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
        _ key: String, keyCode: UInt16, in window: NSWindow, modifiers: NSEvent.ModifierFlags,
        eventType: NSEvent.EventType = .keyDown
    ) throws -> NSEvent {
        try #require(
            NSEvent.keyEvent(
                with: eventType, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: key,
                charactersIgnoringModifiers: key, isARepeat: false, keyCode: keyCode))
    }
}
