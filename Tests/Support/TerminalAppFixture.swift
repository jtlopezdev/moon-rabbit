import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

@MainActor
func firstSubview<View: NSView>(_ type: View.Type, in view: NSView) -> View? {
    if let candidate = view as? View { return candidate }
    return view.subviews.lazy.compactMap { firstSubview(type, in: $0) }.first
}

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
func makeAgentSmokeApp(
    in directory: String, pasteboard: NSPasteboard? = nil, writes: AgentSmokeWrites? = nil
) -> AppFixture {
    let defaults = AppFixture.isolatedDefaults()
    let activity = pasteboard.map { TerminalCopyActivity(defaults: defaults, pasteboard: $0) }
    let delegate = TerminalApplicationDelegate(
        launchPlan: ShellLaunchPlan(
            executable: "/bin/zsh", arguments: ["-f", "-i"], argumentZero: "zsh",
            directory: directory),
        defaults: defaults
    ) { frame in
        let session = startupSession(frame, copyActivity: activity)
        if let prism = session as? PrismSession { writes?.attach(to: prism) }
        return session
    }
    delegate.copyActivity = activity
    // Native tab selection models the user's view in the isolated test host.
    delegate.terminalAttention = TerminalAttentionEnvironment(
        isApplicationActive: { true },
        keyWindow: { [weak delegate] in
            let first = delegate?.controllers.first?.window
            return first?.tabGroup?.selectedWindow ?? first
        },
        requestDockAttention: {
            Issue.record("The active smoke fixture requested Dock attention")
        })
    let app = AppFixture(unlaunched: delegate)
    app.finishLaunching()
    return app
}

func agentSmokeShellCommand(_ launcher: String) -> String {
    let quoted = "'" + launcher.replacingOccurrences(of: "'", with: "'\\''") + "'"
    return quoted + #"; printf 'Agent shell returned: %s\n' "$?""#
}

@MainActor
func agentSmokeTranscript(_ controller: TerminalWindowController) -> String {
    String(decoding: controller.activePane.session.scrollbackExportData(), as: UTF8.self)
}

@MainActor
func waitForAgentSmoke(
    _ description: String, in controller: TerminalWindowController, until condition: () -> Bool
) async throws {
    do {
        try await waitFor(description, timeout: .seconds(20)) {
            // Check the condition once per poll, including after the shell's final output.
            let running = controller.activePane.session.isRunning
            if condition() { return true }
            guard running else { throw WaitFailure.shellExited(description) }
            return false
        }
    } catch {
        print("Program attention: \(controller.activePane.session.attentionEpisodes)")
        print(
            "Native tab badge: \(controller.window?.tab.accessoryView?.accessibilityLabel() ?? "none")"
        )
        print(
            "Terminal buffer after the failed wait for \(description)\n\(agentSmokeTranscript(controller).suffix(2_000))"
        )
        throw error
    }
}

@MainActor
struct AppFixture {
    let application = NSApplication.shared
    let delegate: TerminalApplicationDelegate
    let findPasteboard: NSPasteboard
    private let previousMenu: NSMenu?
    private let previousWindowsMenu: NSMenu?

    init(
        _ plan: ShellLaunchPlan,
        closeConfirmation: TerminalCloseConfirmation = TerminalCloseConfirmation(),
        defaults: UserDefaults = AppFixture.isolatedDefaults(),
        directoryTitlePolling: TerminalDirectoryTitlePolling = .init(),
        // Historical AppKit controls exercise SwiftTerm internals in the test bundle.
        // Production startup, native UI audits and agent runs use the app factory.
        makeSession: @escaping TerminalSessionFactory = { SwiftTermSession(frame: $0) }
    ) {
        // Share queries between this app's panes without touching the user's Find pasteboard.
        let board = NSPasteboard.withUniqueName()
        let delegate = TerminalApplicationDelegate(
            launchPlan: plan, closeConfirmation: closeConfirmation, defaults: defaults,
            directoryTitlePolling: directoryTitlePolling
        ) { frame in
            let session = makeSession(frame)
            (session.view as? LocalProcessTerminalView)?.findPasteboard = board
            (session.view as? PrismTerminalView)?.findPasteboard = board
            return session
        }
        self.init(unlaunched: delegate, findPasteboard: board)
        finishLaunching()
    }

    init(
        unlaunched delegate: TerminalApplicationDelegate,
        findPasteboard: NSPasteboard = .withUniqueName()
    ) {
        #expect(
            !(application.delegate is TerminalApplicationDelegate), "Expected an isolated test host"
        )
        previousMenu = application.mainMenu
        previousWindowsMenu = application.windowsMenu
        self.delegate = delegate
        self.findPasteboard = findPasteboard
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
        delegate.readers.closeAll()
        for controller in delegate.controllers { controller.window?.close() }
        findPasteboard.releaseGlobally()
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

    func splitPane(_ direction: SplitDirection?, in controller: TerminalWindowController) throws {
        switch direction {
        case .right: _ = try splitRight(in: controller)
        case .below:
            let window = try #require(controller.window)
            try press("D", keyCode: UInt16(kVK_ANSI_D), in: window, modifiers: [.command, .shift])
        case nil: break
        }
        try #require(controller.terminalWindow?.splitDirection == direction)
    }

    // In a background host, ⌘D can split a different window because AppKit supplies
    // no key or main window and menu routing falls back to window order.
    func activateAndSplitRight(in controller: TerminalWindowController) async throws
        -> LocalProcessTerminalView
    {
        let window = try #require(controller.window)
        try await activateTestWindow(window)
        let others = delegate.controllers.filter { $0 !== controller }
        let counts = others.map { $0.terminalPanes.count }
        defer { #expect(others.map { $0.terminalPanes.count } == counts) }
        return try splitRight(in: controller)
    }

    func splitRight(in controller: TerminalWindowController) throws -> LocalProcessTerminalView {
        let window = try #require(controller.window)
        let original = controller.terminal
        try press("d", keyCode: 2, in: window)
        let split = controller.terminal
        try #require(split !== original)
        return split
    }

    func keyEvent(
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
