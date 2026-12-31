import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func splitPanesKeepResultsAndInputRequestsIndependent() async throws {
        let (app, controller, window, left, right) = try AppFixture(ProgramBadgeFixture.shell)
            .openSplit()
        try await app.verifyInputAcknowledgment(in: left, other: right, window: window)
        try await controller.verifyBlockedPriority(
            left: left, right: right, window: window)
        try await left.verifyMouseAcknowledgment(window: window)
    }

    @Test
    func identicalCompletionAfterInputSurvivesCoalescedDelivery() async throws {
        let session = SwiftTermSession(frame: TerminalWindow.defaultContentRect)
        let controller = TerminalWindowController(session: session)
        let window = try #require(controller.window).scoped()
        let terminal = try #require(session.view as? LocalProcessTerminalView)
        controller.open(ProgramBadgeFixture.shell)
        terminal.send(txt: "done\n")
        try await window.awaitIndicator("Result Ready")

        terminal.send(txt: "done-then-exit")
        #expect(session.programStatuses.first?.hasReadyResult == false)
        terminal.send(txt: "\n")
        let resultIsVisible = {
            terminal.visibleLines.contains { $0.hasPrefix("second result") }
        }
        try whileHoldingMainActor(
            "the identical completion to finish parsing", until: resultIsVisible)
        #expect(session.programStatuses.first?.hasReadyResult == true)
        #expect(terminal.programStatusRecords.isEmpty)
        try await waitFor("completion and child exit to reach the window") {
            window.title == "Moon Rabbit — Shell exited"
                && window.tab.accessoryView?.accessibilityLabel() == "Result Ready"
        }
        #expect(resultIsVisible())
    }

    @Test
    func focusRedrawsAndShellOutputKeepTheBackgroundTabQuiet() async throws {
        let (app, first, window) = try AppFixture(ProgramBadgeFixture.shell).openWindow()
        try await ProgramBadgeFixture.writeLine("ready", in: first.terminal)
        let second = try await openProgramBadgeTestTab(from: window, in: app)
        let selected = try #require(second.window)

        first.terminal.send(txt: "redraw\n")
        try await eventually(window.title, equals: "Fixture redraw complete")
        try await ProgramBadgeFixture.writeLine("shell-output", in: first.terminal)
        #expect(window.tab.accessoryView == nil)
        try await app.selectOtherNativeTab(window)
        try await app.selectOtherNativeTab(selected)
        try await ProgramBadgeFixture.writeLine("still-quiet", in: first.terminal)
        #expect(window.tab.accessoryView == nil)
    }

    func openProgramBadgeTestTab(from window: NSWindow, in app: AppFixture) async throws
        -> TerminalWindowController
    {
        let tab = try app.open(.newTab, in: window)
        try await waitFor("the new native tab to become selected") {
            window.tabGroup?.selectedWindow === tab.window && tab.window !== window
        }
        return tab
    }
}

extension AppFixture {
    fileprivate func verifyInputAcknowledgment(
        in left: LocalProcessTerminalView, other right: LocalProcessTerminalView, window: NSWindow
    ) async throws {
        left.send(txt: "done\n")
        try await window.awaitIndicator("Result Ready")
        #expect(left.sessionStatuses.first?.hasReadyResult == true)
        try await ProgramBadgeFixture.writeLine("other-pane-input", in: right)
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Result Ready")
        try #require(window.makeFirstResponder(left))
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Result Ready")

        try type("a", keyCode: 0, in: left)
        try await eventually(window.tab.accessoryView, equals: nil)
        #expect(left.sessionStatuses.first?.isAcknowledged == true)
        left.send(txt: "\n")
        try await ProgramBadgeFixture.awaitLine("a", in: left)
        left.send(txt: "done\n")
        try await window.awaitIndicator("Result Ready")
        left.pasteText("accepted paste")
        try await eventually(window.tab.accessoryView, equals: nil)
        left.send(txt: "\n")
        try await ProgramBadgeFixture.awaitLine("accepted paste", in: left)
    }
}

extension TerminalWindowController {
    fileprivate func verifyBlockedPriority(
        left: LocalProcessTerminalView, right: LocalProcessTerminalView, window: NSWindow
    ) async throws {
        left.send(txt: "done\n")
        try await window.awaitIndicator("Result Ready")
        right.send(txt: "block-child\n")
        try await window.awaitIndicator("Needs Input · Right pane")
        #expect(needsInput)
        right.send(txt: "clear-child\n")
        try await window.awaitIndicator("Result Ready")
        #expect(!needsInput)
        #expect(window.subtitle == "Result Ready")
        left.send(txt: "\n")
        try await waitFor("the left result to clear") { window.tab.accessoryView == nil }
        right.send(txt: "done-with-blocked-child\n")
        try await right.verifyAcknowledgedRootPreservesBlockedChild(window: window)
    }
}

extension LocalProcessTerminalView {
    fileprivate func verifyAcknowledgedRootPreservesBlockedChild(window: NSWindow) async throws {
        try await window.awaitIndicator("Needs Input · Right pane")
        pasteText("answer")
        let child = try #require(sessionStatuses.first(where: { $0.id == "prompt" }))
        #expect(child.state == .blocked)
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Needs Input · Right pane")
        feed(text: "\u{1B}]7501;id=prompt:state=clear\u{7}")
        try await waitFor("the cleared child to leave no badge") { window.tab.accessoryView == nil }
    }

    fileprivate func verifyMouseAcknowledgment(window: NSWindow) async throws {
        send(txt: "mouse-done\n")
        try await waitFor("the program to enable mouse input and report its result") {
            sessionStatuses.first?.app == "fixture-mouse"
                && window.tab.accessoryView?.accessibilityLabel() == "Result Ready"
        }
        mouseMoved(with: try window.mouseEvent(.mouseMoved, in: self))
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        #expect(window.tab.accessoryView?.accessibilityLabel() == "Result Ready")
        mouseDown(with: try window.mouseEvent(.leftMouseDown, in: self))
        let rows = 0..<terminalDimensions.rows
        try await waitFor("the child to report its mouse bytes") {
            visibleRowsText(rows).contains { $0.hasPrefix("mouse=<") && $0.hasSuffix(">") }
        }
        let output = visibleRowsText(rows).joined(separator: "\n")
        let packets = /mouse=<1b5b4d43([0-9a-f]{4})1b5b4d20\1>/
        #expect(output.firstMatch(of: packets) != nil, "\(output)")
        try await eventually(window.tab.accessoryView, equals: nil)
    }
}

extension NSWindow {
    fileprivate func mouseEvent(_ type: NSEvent.EventType, in terminal: NSView) throws -> NSEvent {
        try #require(
            NSEvent.mouseEvent(
                with: type, location: terminal.convert(NSPoint(x: 10, y: 10), to: nil),
                modifierFlags: [], timestamp: 0, windowNumber: windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 0))
    }

    func awaitVisibleBadge(_ label: String, shownIn window: NSWindow) async throws -> NSView {
        try await waitFor("the visible tab bar to show \(label)") {
            let badge = self.tab.accessoryView
            return badge?.window === window && badge?.isHiddenOrHasHiddenAncestor == false
                && badge?.accessibilityLabel() == label
        }
        return try #require(self.tab.accessoryView)
    }

    func awaitBadgeRemoval(_ badge: NSView) async throws {
        try await eventually(self.tab.accessoryView == nil && badge.window == nil)
    }

    func awaitIndicator(_ label: String?) async throws {
        try await eventually(tab.accessoryView?.accessibilityLabel(), equals: label)
    }
}
