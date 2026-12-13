import AppKit
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func defaultBellCoalescesABurstWithoutFlashing() async throws {
        let session = try #require(
            startupSession(TerminalWindow.defaultContentRect) as? SwiftTermSession)
        defer { session.close() }
        let terminal = try #require(session.view as? LocalProcessTerminalView)
        let recorder = TerminalEventRecorder(session)
        terminal.processDelegate = recorder
        terminal.wantsLayer = true
        let layer = try #require(terminal.layer)
        try #require(terminal.bellStyle.playsSound && !terminal.bellStyle.flashes)
        terminal.feed(text: "ready")
        await drainTerminalCallbacks()
        #expect(recorder.bells.isEmpty)

        terminal.feed(text: String(repeating: "\u{7}", count: 64) + ">")
        #expect(recorder.bells.isEmpty)
        // Inspect the layer before the short flash animation could finish.
        terminal.eventQueue.drain()
        #expect(recorder.bells == [.sound])
        #expect(layer.sublayers?.contains { $0.animation(forKey: "visualBell") != nil } != true)
        await drainTerminalCallbacks()
        #expect(recorder.bells == [.sound])
        #expect(terminal.visibleRowsText(0..<1) == ["ready>"])
        #expect(terminal.accessibilityValue() as? String == "ready>")
    }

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
        let app = bellAttentionApp(attention)
        defer { app.close() }
        let source = try #require(app.delegate.controllers.first)
        let window = try #require(source.window)
        let terminal = source.terminal
        attention.keyTab = window
        try await waitFor("the terminal bell fixture to be ready") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows).contains("bell-ready")
        }
        try app.press("t", keyCode: 17, in: window)
        let other = try #require(app.delegate.controllers.last?.window)
        let group = try #require(window.tabGroup)
        try await waitFor("the other native tab to be selected") { group.selectedWindow === other }

        terminal.send(txt: "ring\n")
        try await waitFor("the hidden tab to mark its unread bell") {
            window.tab.accessoryView?.accessibilityLabel() == "Bell Rang"
        }
        #expect(other.tab.accessoryView == nil)
        #expect(attention.dockRequests == 0)
        try await app.selectOtherNativeTab(window)
        try await waitFor("the viewed tab to clear its bell") { window.tab.accessoryView == nil }
    }

    @Test
    func aRepeatedUnreadBellOnlyRequestsDockAttentionOnce() async throws {
        let attention = BellAttentionProbe()
        attention.isActive = false
        let app = bellAttentionApp(attention)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let pane = try #require(controller.terminalPanes.first)
        let window = try #require(controller.window)
        let bells = DeliveryRecorder(pane.session)
        controller.terminal.send(txt: "ring\n")
        try await waitFor("the first background bell") { bells.count == 1 }
        let badge = try #require(window.tab.accessoryView)
        #expect(attention.dockRequests == 1)

        // SwiftTerm has a 100 ms debounce before delivering another BEL.
        try await Task.sleep(for: .milliseconds(150))
        controller.terminal.send(txt: "ring\n")
        try await waitFor("the second background bell to reach the app") { bells.count == 2 }
        #expect(attention.dockRequests == 1 && window.tab.accessoryView === badge)
        attention.isActive = true
        app.delegate.applicationDidBecomeActive(
            Notification(name: NSApplication.didBecomeActiveNotification))
        #expect(pane.hasUnreadBell)
        attention.keyTab = window
        app.delegate.applicationDidBecomeActive(
            Notification(name: NSApplication.didBecomeActiveNotification))
        #expect(!pane.hasUnreadBell && window.tab.accessoryView == nil)
    }

    @Test
    func focusingOneSplitPaneClearsOnlyItsOwnUnreadBell() async throws {
        let attention = BellAttentionProbe()
        attention.isActive = false
        let app = bellAttentionApp(attention)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let original = controller.terminal
        let split = try app.splitRight(in: controller)
        let first = try #require(controller.terminalPanes.first)
        let second = try #require(controller.terminalPanes.last)
        original.send(txt: "ring\n")
        split.send(txt: "ring\n")
        try await waitFor("both panes to record their own bell") {
            first.hasUnreadBell && second.hasUnreadBell
        }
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
    func closingABellPaneClearsItsIndicatorAfterTheChildExits() async throws {
        let attention = BellAttentionProbe()
        attention.isActive = false
        let app = bellAttentionApp(attention)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let pane = try #require(controller.terminalPanes.first)
        controller.terminal.send(txt: "exit-ring\n")
        try await waitFor("the bell from a shell that has exited") {
            pane.hasUnreadBell && !pane.session.isRunning
        }
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Bell Rang")
        window.close()
        #expect(!pane.hasUnreadBell && window.tab.accessoryView == nil)
    }

    @Test
    func foregroundBellIsDeliveredWithoutMarkingTheViewedPane() async throws {
        let attention = BellAttentionProbe()
        let app = bellAttentionApp(attention)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let pane = try #require(controller.terminalPanes.first)
        let window = try #require(controller.window)
        attention.keyTab = window
        let bells = DeliveryRecorder(pane.session)
        controller.terminal.send(txt: "ring\n")
        try await waitFor("the focused terminal to receive the bell") { bells.count == 1 }
        #expect(window.tab.accessoryView == nil && attention.dockRequests == 0)
    }

    @Test
    func aProgramBadgeTakesPrecedenceWithoutConsumingAnUnreadBell() async throws {
        let attention = BellAttentionProbe()
        let app = bellAttentionApp(attention)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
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
        try await waitFor("the split's shell to own its terminal before closing") {
            controller.activePane.session.foregroundActivity() == .shell
        }
        try #require(controller.terminal === split)
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Bell Rang")
        try app.press("w", keyCode: 13, in: window)
        #expect(app.delegate.pendingClosePrompt == nil)
        #expect(controller.terminalPanes.count == 1 && controller.terminal === original)
        #expect(window.tab.accessoryView == nil)
    }

    private func expectBadge(_ label: String, in window: NSWindow) async throws {
        try await waitFor("the native tab to show \(label)") {
            window.tab.accessoryView?.accessibilityLabel() == label
        }
    }

    private func bellAttentionApp(_ attention: BellAttentionProbe) -> AppFixture {
        let delegate = TerminalApplicationDelegate(
            launchPlan: bellAttentionShell, defaults: AppFixture.isolatedDefaults()
        ) { frame in
            let session = SwiftTermSession(frame: frame)
            (session.view as? LocalProcessTerminalView)?.bellStyle = .visual
            return session
        }
        delegate.terminalAttention = attention.environment
        let app = AppFixture(unlaunched: delegate)
        app.finishLaunching()
        return app
    }

    private var bellAttentionShell: ShellLaunchPlan {
        shellFixture(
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
