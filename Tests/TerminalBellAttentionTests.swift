import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func terminalAttentionSamplesTheAppsActualActivation() {
        let environment = TerminalAttentionEnvironment()
        let expected: TerminalPaneExposure =
            NSApplication.shared.isActive ? .inactiveTerminal : .inactiveApplication
        #expect(environment.exposure(in: nil, paneIsActive: false) == expected)
    }

    @Test
    func aBellMarksAnUnselectedNativeTabUntilItIsViewed() async throws {
        let attention = BellAttentionProbe()
        let (app, source, window) = try bellAttentionApp(attention).openWindow()
        let terminal = source.terminal
        attention.keyTab = window
        try await terminal.expectVisibleLine("bell-ready")
        let other = try #require(app.open(.newTab, in: window).window)
        let group = try #require(window.tabGroup)
        try await waitFor("the other native tab to be selected") { group.selectedWindow === other }

        terminal.send(txt: "ring\n")
        try await eventually(window.tab.accessoryView?.accessibilityLabel(), equals: "Bell Rang")
        #expect(other.tab.accessoryView == nil)
        #expect(attention.dockRequests == 0)
        try await app.selectOtherNativeTab(window)
        try await waitFor("the viewed tab to clear its bell") { window.tab.accessoryView == nil }
    }

    enum BellEvent: CaseIterable {
        case viewed, repeated, exit
    }

    @Test(arguments: BellEvent.allCases)
    func bellIndicationWhileViewingAndAfterExit(event: BellEvent) async throws {
        let attention = BellAttentionProbe()
        attention.isActive = event == .viewed
        let (app, controller, window) = try hostedBellApp(attention).openWindow()
        let pane = try #require(controller.terminalPanes.first)
        if event == .viewed { attention.keyTab = window }
        if event == .exit {
            try await controller.terminal.sendLine(
                "exit-ring", until: pane.hasUnreadBell && !pane.session.isRunning)
            #expect(window.tab.accessoryView?.accessibilityLabel() == "Bell Rang")
            window.close()
        } else {
            let bells = DeliveryRecorder(pane.session)
            try await controller.terminal.sendLine("ring", until: bells.count == 1)
            if event == .repeated {
                try await repeatUnreadBell(bells, in: app, attention: attention)
            } else {
                #expect(attention.dockRequests == 0)
            }
        }
        #expect(!pane.hasUnreadBell && window.tab.accessoryView == nil)
    }

    private func repeatUnreadBell(
        _ bells: DeliveryRecorder, in app: HostedCommandWindow, attention: BellAttentionProbe
    ) async throws {
        let controller = app.controller
        let window = app.window
        let pane = try #require(controller.terminalPanes.first)
        let badge = try #require(window.tab.accessoryView)
        #expect(attention.dockRequests == 1)

        // SwiftTerm has a 100 ms debounce before delivering another BEL.
        try await Task.sleep(for: .milliseconds(150))
        try await controller.terminal.sendLine("ring", until: bells.count == 2)
        #expect(attention.dockRequests == 1 && window.tab.accessoryView === badge)
        attention.isActive = true
        app.delegate.applicationDidBecomeActive(
            Notification(name: NSApplication.didBecomeActiveNotification))
        #expect(pane.hasUnreadBell)
        attention.keyTab = window
        app.delegate.applicationDidBecomeActive(
            Notification(name: NSApplication.didBecomeActiveNotification))
    }

    @Test
    func focusingOneSplitPaneClearsOnlyItsOwnUnreadBell() async throws {
        let attention = BellAttentionProbe()
        attention.isActive = false
        let app = try hostedBellApp(attention).scoped()
        let window = app.window
        let original = app.controller.terminal
        try app.split(.right)
        let split = app.controller.terminal
        try #require(original.selectionPasteboard.name != .general)
        try #require(split.selectionPasteboard === original.selectionPasteboard)
        let first = try #require(app.controller.terminalPanes.first)
        let second = try #require(app.controller.terminalPanes.last)
        original.send(txt: "ring\n")
        try await split.sendLine("ring", until: first.hasUnreadBell && second.hasUnreadBell)
        #expect(attention.dockRequests == 2)
        attention.isActive = true
        attention.keyTab = window
        app.delegate.applicationDidBecomeActive(
            Notification(name: NSApplication.didBecomeActiveNotification))
        #expect(first.hasUnreadBell && !second.hasUnreadBell && window.tab.accessoryView != nil)
        try #require(window.makeFirstResponder(original))
        #expect(!first.hasUnreadBell && window.tab.accessoryView == nil)
    }

    @Test
    func aProgramBadgeTakesPrecedenceWithoutConsumingAnUnreadBell() async throws {
        let attention = BellAttentionProbe()
        let (app, controller, window) = try bellAttentionApp(attention).openWindow()
        let original = controller.terminal
        attention.keyTab = window
        let split = try app.splitRight(in: controller)
        original.send(txt: "ring\n")
        try await expectBadge("Bell Rang", in: window)
        original.send(txt: "blocked\n")
        try await expectBadge("Needs Input · Left pane", in: window)
        original.send(txt: "clear\n")
        try await expectBadge("Bell Rang", in: window)
        #expect(attention.dockRequests == 0)
        try await eventually(controller.activePane.session.foregroundActivity(), equals: .shell)
        try #require(controller.terminal === split)
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Bell Rang")
        try app.press(.close, in: window)
        #expect(app.delegate.pendingClosePrompt == nil)
        #expect(controller.terminalPanes.count == 1 && controller.terminal === original)
        #expect(window.tab.accessoryView == nil)
    }

    private func expectBadge(_ label: String, in window: NSWindow) async throws {
        try await eventually(window.tab.accessoryView?.accessibilityLabel(), equals: label)
    }

    private func visualBellSession(_ frame: NSRect) -> any TerminalSession {
        let session = SwiftTermSession(frame: frame)
        session.terminal.bellStyle = .visual
        return session
    }

    private func hostedBellApp(_ attention: BellAttentionProbe) throws -> HostedCommandWindow {
        try HostedCommandWindow(
            bellAttentionShell, configure: { $0.terminalAttention = attention.environment })
    }

    private func bellAttentionApp(_ attention: BellAttentionProbe) -> AppFixture {
        let delegate = TerminalApplicationDelegate(
            launchPlan: bellAttentionShell, defaults: AppFixture.isolatedDefaults(),
            makeSession: visualBellSession)
        delegate.terminalAttention = attention.environment
        let app = AppFixture(unlaunched: delegate)
        app.finishLaunching()
        return app
    }
}

@MainActor
private final class BellAttentionProbe {
    var isActive = true
    weak var keyTab: NSWindow?
    private(set) var dockRequests = 0

    var environment: TerminalAttentionEnvironment {
        TerminalAttentionEnvironment(
            isApplicationActive: { [self] in isActive },
            keyWindow: { [self] in keyTab?.tabGroup?.selectedWindow ?? keyTab },
            requestDockAttention: { [self] in dockRequests += 1 })
    }
}

@MainActor
private final class DeliveryRecorder {
    private(set) var count = 0

    init(_ session: any TerminalSession) {
        let receive = session.onEvent
        session.onEvent = { [weak self] event in
            receive?(event)
            if case .bell = event { self?.count += 1 }
        }
    }
}

private let bellAttentionShell = shellFixture(
    #"""
    /bin/stty -echo || exit 1
    printf 'bell-ready\n'
    while IFS= read -r command; do
        case "$command" in
            ring) printf '\007bell-delivered\n' ;;
            blocked) printf '\033]7501;state=blocked\007\rblocked-delivered\n' ;;
            clear) printf '\033]7501;state=clear\007\rclear-delivered\n' ;;
            exit-ring) printf '\007final-bell\n'; exit 0 ;;
        esac
    done
    """#)
