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
        try await ProgramBadgeFixture.writeLine("other-pane-input", in: right)
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Result Ready")
        try #require(window.makeFirstResponder(left))
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Result Ready")

        try app.type("a", keyCode: 0, in: left)
        try await waitFor("the reporting pane's input to acknowledge completion") {
            window.tab.accessoryView == nil
        }
        #expect(left.programStatusRecords.first?.isAcknowledged == true)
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
    func oneShotCompletionSurvivesProcessExitAndClearsOnFreshLaunch() async throws {
        let controller = TerminalWindowController()
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        controller.open(shellFixture(#"printf '\033]7501;state=done\007'"#))
        try await waitFor("the completed child to exit with its result still marked") {
            window.title == TerminalTabTitle.exited(status: 0)
                && window.tab.accessoryView?.accessibilityLabel() == "Result Ready"
        }
        controller.open(shellFixture("printf 'fresh-launch\\n'; IFS= read -r line"))
        try await waitFor("the new child to start") {
            controller.terminal.visibleRowsText(0..<controller.terminal.terminalDimensions.rows)
                .contains("fresh-launch")
        }
        #expect(window.tab.accessoryView == nil)
        #expect(controller.terminal.programStatusRecords.isEmpty)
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
        right.send(txt: "done-with-blocked-child\n")
        try await verifyAcknowledgedRootPreservesBlockedChild(in: right, window: window)
    }

    private func verifyAcknowledgedRootPreservesBlockedChild(
        in terminal: LocalProcessTerminalView, window: NSWindow
    ) async throws {
        try await awaitIndicator("Needs Input", in: window)
        terminal.pasteText("answer")
        try await waitFor("the root result to be acknowledged") {
            terminal.programStatusRecords.first(where: { $0.id.isEmpty })?.isAcknowledged == true
        }
        let child = try #require(terminal.programStatusRecords.first(where: { $0.id == "prompt" }))
        #expect(child.effectiveApp == "fixture-backup")
        #expect(child.state == .blocked)
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Needs Input")
        terminal.send(txt: "\nclear-child\n")
        try await awaitIndicator("Result Ready", in: window)
    }

    private func verifyMouseAcknowledgment(in terminal: LocalProcessTerminalView, window: NSWindow)
        async throws
    {
        terminal.send(txt: "mouse-done\n")
        try await waitFor("the program to enable mouse input and report its result") {
            terminal.programStatusRecords.first?.app == "fixture-mouse"
                && window.tab.accessoryView?.accessibilityLabel() == "Result Ready"
        }
        terminal.mouseMoved(with: try mouseEvent(.mouseMoved, in: terminal, window: window))
        #expect(terminal.programStatusRecords.first?.isAcknowledged == false)
        terminal.mouseDown(with: try mouseEvent(.leftMouseDown, in: terminal, window: window))
        #expect(terminal.programStatusRecords.first?.isAcknowledged == true)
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

    private func openProgramBadgeTestTab(from window: NSWindow, in app: AppFixture) async throws
        -> TerminalWindowController
    {
        try app.press("t", keyCode: 17, in: window)
        let tab = try #require(app.delegate.controllers.last)
        try await waitFor("the new native tab to become selected") {
            window.tabGroup?.selectedWindow === tab.window && tab.window !== window
        }
        return tab
    }

    private func awaitVisibleBadge(_ label: String, on tab: NSWindow, shownIn window: NSWindow)
        async throws -> NSView
    {
        try await waitFor("the visible tab bar to show \(label)") {
            let badge = tab.tab.accessoryView
            return badge?.window === window && badge?.isHiddenOrHasHiddenAncestor == false
                && badge?.accessibilityLabel() == label
        }
        return try #require(tab.tab.accessoryView)
    }

    private func awaitBadgeRemoval(_ badge: NSView, from tab: NSWindow) async throws {
        try await waitFor("the badge to leave the native tab bar") {
            tab.tab.accessoryView == nil && badge.window == nil
        }
    }

    private func awaitIndicator(_ label: String, in window: NSWindow) async throws {
        try await waitFor("the tab to indicate \(label)") {
            window.tab.accessoryView?.accessibilityLabel() == label
        }
    }
}
