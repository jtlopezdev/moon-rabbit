import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func splitPanesKeepResultsAndInputRequestsIndependent() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let left = controller.terminal
        let right = try app.splitRight(in: controller)
        try await verifyInputAcknowledgment(in: left, other: right, window: window, app: app)
        try await verifyBlockedPriority(
            left: left, right: right, window: window, controller: controller)
        try await verifyMouseAcknowledgment(in: left, window: window)
    }

    private func verifyInputAcknowledgment(
        in left: LocalProcessTerminalView, other right: LocalProcessTerminalView, window: NSWindow,
        app: AppFixture
    ) async throws {
        left.send(txt: "done\n")
        try await awaitIndicator("Result Ready", in: window)
        #expect(left.sessionStatuses.first?.hasReadyResult == true)
        try await ProgramBadgeFixture.writeLine("other-pane-input", in: right)
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Result Ready")
        try #require(window.makeFirstResponder(left))
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Result Ready")

        try app.type("a", keyCode: 0, in: left)
        try await waitFor("the reporting pane's input to acknowledge completion") {
            window.tab.accessoryView == nil
        }
        #expect(left.sessionStatuses.first?.isAcknowledged == true)
        left.send(txt: "\n")
        try await ProgramBadgeFixture.awaitLine("a", in: left)
        left.send(txt: "done\n")
        try await awaitIndicator("Result Ready", in: window)
        left.pasteText("accepted paste")
        try await waitFor("sent paste to acknowledge the new result") {
            window.tab.accessoryView == nil
        }
        left.send(txt: "\n")
        try await ProgramBadgeFixture.awaitLine("accepted paste", in: left)
    }

    @Test
    func resultSurvivesNativeTabSwitchesUntilTheProgramClearsIt() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let window = try #require(first.window)
        try await ProgramBadgeFixture.writeLine("ready", in: first.terminal)
        let second = try await openProgramBadgeTestTab(from: window, in: app)
        let selected = try #require(second.window)
        first.terminal.send(txt: "done-and-prompt\n")
        let badge = try await awaitVisibleBadge("Result Ready", on: window, shownIn: selected)
        #expect(second.terminal.sessionStatuses.isEmpty && selected.tab.accessoryView == nil)
        try await waitFor("the next shell prompt") { window.title == "Fixture shell prompt" }
        #expect(window.tab.accessoryView === badge)

        try await app.selectOtherNativeTab(window)
        _ = try await awaitVisibleBadge("Result Ready", on: window, shownIn: window)
        try await app.selectOtherNativeTab(selected)
        _ = try await awaitVisibleBadge("Result Ready", on: window, shownIn: selected)
        first.terminal.feed(text: "\u{1B}]7501;state=idle\u{7}")
        try await awaitBadgeRemoval(badge, from: window)
        #expect(window.subtitle.isEmpty)
    }

    @Test
    func identicalCompletionAfterInputSurvivesCoalescedDelivery() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        let controller = TerminalWindowController(session: session)
        let window = try #require(controller.window)
        defer { window.close() }
        let terminal = try #require(session.view as? LocalProcessTerminalView)
        controller.open(ProgramBadgeFixture.shell)
        terminal.send(txt: "done\n")
        try await awaitIndicator("Result Ready", in: window)

        terminal.send(txt: "done-then-exit")
        #expect(session.programStatuses.first?.hasReadyResult == false)
        terminal.send(txt: "\n")
        try whileHoldingMainActor("the identical completion to finish parsing") {
            terminal.visibleRowsText(0..<terminal.terminalDimensions.rows)
                .contains { $0.hasPrefix("second result") }
        }
        #expect(session.programStatuses.first?.hasReadyResult == true)
        #expect(terminal.programStatusRecords.isEmpty)
        try await waitFor("completion and child exit to reach the window") {
            window.title == TerminalTabTitle.exited(status: 0)
                && window.tab.accessoryView?.accessibilityLabel() == "Result Ready"
        }
        let scrollback = String(decoding: terminal.getBufferAsData(), as: UTF8.self)
        #expect(scrollback.contains("second result"))
    }

    @Test
    func focusRedrawsAndShellOutputKeepTheBackgroundTabQuiet() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let window = try #require(first.window)
        try await ProgramBadgeFixture.writeLine("ready", in: first.terminal)
        let second = try await openProgramBadgeTestTab(from: window, in: app)
        let selected = try #require(second.window)

        first.terminal.send(txt: "redraw\n")
        try await waitFor("the child to finish its cursor redraw") {
            window.title == "Fixture redraw complete"
        }
        try await ProgramBadgeFixture.writeLine("shell-output", in: first.terminal)
        #expect(window.tab.accessoryView == nil)
        try await app.selectOtherNativeTab(window)
        try await app.selectOtherNativeTab(selected)
        try await ProgramBadgeFixture.writeLine("still-quiet", in: first.terminal)
        #expect(window.tab.accessoryView == nil)
    }

    @Test
    func selectingNativeTabKeepsNeedsInputVisibleUntilProgramResumes() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let window = try #require(first.window)
        try await ProgramBadgeFixture.writeLine("ready", in: first.terminal)
        let second = try await openProgramBadgeTestTab(from: window, in: app)
        let selected = try #require(second.window)
        first.terminal.send(txt: "blocked\n")
        let badge = try await awaitVisibleBadge("Needs Input", on: window, shownIn: selected)

        try await app.selectOtherNativeTab(window)
        let selectedBadge = try await awaitVisibleBadge("Needs Input", on: window, shownIn: window)
        #expect(selectedBadge === badge)
        first.terminal.send(txt: "working\n")
        try await awaitBadgeRemoval(badge, from: window)
        #expect(!first.needsInput)
    }

    private func verifyBlockedPriority(
        left: LocalProcessTerminalView, right: LocalProcessTerminalView, window: NSWindow,
        controller: TerminalWindowController
    ) async throws {
        left.send(txt: "done\n")
        try await awaitIndicator("Result Ready", in: window)
        right.send(txt: "block-child\n")
        try await awaitIndicator("Needs Input", in: window)
        #expect(controller.needsInput)
        right.send(txt: "clear-child\n")
        try await awaitIndicator("Result Ready", in: window)
        #expect(!controller.needsInput)
        #expect(window.subtitle == "Result Ready")
        left.send(txt: "\n")
        try await waitFor("the left result to clear") { window.tab.accessoryView == nil }
        right.send(txt: "done-with-blocked-child\n")
        try await verifyAcknowledgedRootPreservesBlockedChild(in: right, window: window)
    }

    private func verifyAcknowledgedRootPreservesBlockedChild(
        in terminal: LocalProcessTerminalView, window: NSWindow
    ) async throws {
        try await awaitIndicator("Needs Input", in: window)
        terminal.pasteText("answer")
        let child = try #require(terminal.sessionStatuses.first(where: { $0.id == "prompt" }))
        #expect(child.state == .blocked)
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Needs Input")
        terminal.feed(text: "\u{1B}]7501;id=prompt:state=clear\u{7}")
        try await waitFor("the cleared child to leave no badge") { window.tab.accessoryView == nil }
    }

    private func verifyMouseAcknowledgment(in terminal: LocalProcessTerminalView, window: NSWindow)
        async throws
    {
        terminal.send(txt: "mouse-done\n")
        try await waitFor("the program to enable mouse input and report its result") {
            terminal.sessionStatuses.first?.app == "fixture-mouse"
                && window.tab.accessoryView?.accessibilityLabel() == "Result Ready"
        }
        terminal.mouseMoved(with: try mouseEvent(.mouseMoved, in: terminal, window: window))
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Result Ready")
        terminal.mouseDown(with: try mouseEvent(.leftMouseDown, in: terminal, window: window))
        let rows = 0..<terminal.terminalDimensions.rows
        try await waitFor("the child to report its mouse bytes") {
            terminal.visibleRowsText(rows).contains { $0.hasPrefix("mouse=<") && $0.hasSuffix(">") }
        }
        let output = terminal.visibleRowsText(rows).joined(separator: "\n")
        let packets = /mouse=<1b5b4d43([0-9a-f]{4})1b5b4d20\1>/
        #expect(output.firstMatch(of: packets) != nil, "\(output)")
        try await waitFor("the forwarded mouse press to acknowledge completion") {
            window.tab.accessoryView == nil
        }
    }

    private func mouseEvent(_ type: NSEvent.EventType, in terminal: NSView, window: NSWindow) throws
        -> NSEvent
    {
        try #require(
            NSEvent.mouseEvent(
                with: type, location: terminal.convert(NSPoint(x: 10, y: 10), to: nil),
                modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 0))
    }

    func openProgramBadgeTestTab(from window: NSWindow, in app: AppFixture) async throws
        -> TerminalWindowController
    {
        try app.press("t", keyCode: 17, in: window)
        let tab = try #require(app.delegate.controllers.last)
        try await waitFor("the new native tab to become selected") {
            window.tabGroup?.selectedWindow === tab.window && tab.window !== window
        }
        return tab
    }

    func awaitVisibleBadge(_ label: String, on tab: NSWindow, shownIn window: NSWindow)
        async throws -> NSView
    {
        try await waitFor("the visible tab bar to show \(label)") {
            let badge = tab.tab.accessoryView
            return badge?.window === window && badge?.isHiddenOrHasHiddenAncestor == false
                && badge?.accessibilityLabel() == label
        }
        return try #require(tab.tab.accessoryView)
    }

    func awaitBadgeRemoval(_ badge: NSView, from tab: NSWindow) async throws {
        try await waitFor("the badge to leave the native tab bar") {
            tab.tab.accessoryView == nil && badge.window == nil
        }
    }

    func awaitIndicator(_ label: String?, in window: NSWindow) async throws {
        try await waitFor("the tab indicator to show \(label ?? "no badge")") {
            window.tab.accessoryView?.accessibilityLabel() == label
        }
    }
}
