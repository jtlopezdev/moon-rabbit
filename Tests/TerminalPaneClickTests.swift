// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [SplitDirection.right, .below], [false, true])
    func clickingSplitPaneRoutesTypingOnlyToItsChild(direction: SplitDirection, padding: Bool)
        async throws
    {
        let fixture = PaneClickFixture()
        defer { fixture.close() }
        let controller = try #require(fixture.app.delegate.controllers.first)
        let window = try #require(controller.window)
        let first = controller.terminal
        let second = try await fixture.split(direction, in: controller)
        try fixture.app.pressFocusPaneShortcut(in: window)
        try #require(window.firstResponder === first)
        let sends = first.process.sendCount
        try PaneClickFixture.click(second, padding: padding)
        #expect(controller.terminal === second)
        #expect(window.firstResponder === second)
        #expect(window.accessibilityFocusedUIElement as? NSView === second)
        let split = try #require(second.superview?.superview as? NSSplitView)
        try checkFocusEdge(split, first: false)

        // Send the next key through the window, without selecting a recipient.
        let key = try fixture.app.keyEvent(
            "x", keyCode: UInt16(kVK_ANSI_X), in: window, modifiers: [])
        window.sendEvent(key)
        #expect(first.process.sendCount == sends)
        try await fixture.checkInput(first, second, pendingInSecond: "x")
    }

    @Test
    func splitClickKeepsSelectionAndFindInTheirOwnPanes() async throws {
        let fixture = PaneClickFixture()
        defer { fixture.close() }
        let controller = try #require(fixture.app.delegate.controllers.first)
        let window = try #require(controller.window)
        let first = controller.terminal
        let second = try await fixture.split(.right, in: controller)
        let field = try enterFindQuery("needle", in: second, app: fixture.app)
        try #require(window.firstResponder === field.currentEditor())
        let split = try #require(first.superview?.superview as? NSSplitView)
        try checkFocusEdge(split, first: false)
        try fixture.dragWord(in: first)
        #expect(controller.terminal === first && window.firstResponder === first)
        try checkFocusEdge(split, first: true)
        #expect(first.accessibilitySelectedText() == "ready")
        #expect(field.stringValue == "needle")
        try PaneClickFixture.click(second, padding: true)
        #expect(window.firstResponder === second)
        try checkFocusEdge(split, first: false)
        #expect(first.accessibilitySelectedText() == "ready")
        #expect(field.stringValue == "needle")
        try await fixture.checkInput(first, second)
    }

    @Test
    func splitFocusLeavesControlsAndDividerToAppKit() async throws {
        let fixture = PaneClickFixture()
        defer { fixture.close() }
        let controller = try #require(fixture.app.delegate.controllers.first)
        let window = try #require(controller.window)
        let first = controller.terminal
        let second = try await fixture.split(.right, in: controller)
        second.scrollerStyle = .legacy
        let field = try enterFindQuery("ready", in: second, app: fixture.app)
        let scroller = try #require(second.subviews.compactMap { $0 as? NSScroller }.first)
        let split = try #require(second.superview?.superview as? TerminalSplitView)
        try fixture.app.pressFocusPaneShortcut(in: window)
        try #require(window.firstResponder === first)
        window.contentView?.layoutSubtreeIfNeeded()
        for view in [field, scroller] as [NSView] {
            try fixture.checkControlHit(in: view, split: split)
            #expect(window.firstResponder === first)
        }
        let pane = try #require(first.superview)
        let divider = NSPoint(x: pane.frame.maxX + split.dividerThickness / 2, y: pane.frame.midY)
        split.focusPane(at: split.convert(divider, to: nil))
        #expect(window.firstResponder === first)
    }

    @Test
    func modifiedClicksDoNotRetargetTyping() async throws {
        let fixture = PaneClickFixture()
        defer { fixture.close() }
        let controller = try #require(fixture.app.delegate.controllers.first)
        let window = try #require(controller.window)
        let first = controller.terminal
        let second = try await fixture.split(.right, in: controller)
        try #require(window.firstResponder === second)
        for flags: NSEvent.ModifierFlags in [.command, .control] {
            try PaneClickFixture.click(first, padding: true, modifiers: flags)
            #expect(window.firstResponder === second)
        }
        try await fixture.checkInput(first, second)
    }

    @Test
    func splitClickReportsOnlyTheTerminalPressAndRelease() async throws {
        let fixture = PaneClickFixture()
        defer { fixture.close() }
        let controller = try #require(fixture.app.delegate.controllers.first)
        let window = try #require(controller.window)
        let first = controller.terminal
        let second = try await fixture.split(.right, in: controller)
        for pane in [first, second] {
            pane.feed(text: "\u{1b}[?1002h\u{1b}[?1006h")
            try #require(pane.currentMouseMode == .buttonEventTracking)
        }
        let firstSends = first.process.sendCount
        let secondSends = second.process.sendCount
        try PaneClickFixture.click(first, padding: false)
        #expect(window.firstResponder === first)
        try await waitFor("SwiftTerm mouse reports") { first.process.sendCount >= firstSends + 2 }
        #expect(first.process.sendCount == firstSends + 2)
        #expect(second.process.sendCount == secondSends)
        try PaneClickFixture.click(second, padding: true)
        #expect(window.firstResponder === second)
        await drainTerminalCallbacks()
        #expect(first.process.sendCount == firstSends + 2)
        #expect(second.process.sendCount == secondSends)
    }
}

@MainActor
private struct PaneClickFixture {
    let app: AppFixture
    private let board = NSPasteboard.withUniqueName()
    private let input = FindInput(prompt: "ready")

    init() {
        #if MOON_RABBIT_EXPERIMENTAL
            let activity = TerminalCopyActivity(
                defaults: AppFixture.isolatedDefaults(), pasteboard: board)
        #endif
        app = AppFixture(input.shell) { [board] in
            let session = SwiftTermSession(frame: $0, clipboardPasteboard: board)
            #if MOON_RABBIT_EXPERIMENTAL
                session.terminal.copyActivity = activity
            #endif
            return session
        }
    }

    func close() {
        app.close()
        board.releaseGlobally()
    }

    func split(_ direction: SplitDirection, in controller: TerminalWindowController)
        async throws -> LocalProcessTerminalView
    {
        let window = try #require(controller.window)
        let first = controller.terminal
        try app.splitPane(direction, in: controller)
        let second = controller.terminal
        try await waitFor("both children to disable echo") {
            [first, second].allSatisfy { $0.visibleRowsText(0..<1) == [input.prompt] }
        }
        try #require(first.process.shellPid != second.process.shellPid)
        try await activateTestWindow(window)
        return second
    }

    func checkInput(
        _ first: LocalProcessTerminalView, _ second: LocalProcessTerminalView,
        pendingInSecond: String = ""
    ) async throws {
        try await input.expectLines([], in: first, marker: "primary")
        try await input.expectLines([], in: second, marker: "secondary", pending: pendingInSecond)
    }

    // Stop before AppKit enters its own tracking loop for the control.
    func checkControlHit(in view: NSView, split: TerminalSplitView) throws {
        let content = try #require(view.window?.contentView)
        let point = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
        let hit = try #require(content.hitTest(view.convert(point, to: content.superview)))
        try #require(hit === view || hit.isDescendant(of: view))
        split.focusPane(at: view.convert(point, to: nil))
    }

    static func click(_ terminal: NSView, padding: Bool, modifiers: NSEvent.ModifierFlags = [])
        throws
    {
        let chrome = try #require(terminal.superview as? TerminalPaneChrome)
        let content = try #require(terminal.window?.contentView)
        let x = padding ? terminal.frame.minX / 2 : terminal.frame.midX
        let point = NSPoint(x: x, y: terminal.frame.midY)
        let hit = try #require(content.hitTest(chrome.convert(point, to: content.superview)))
        try #require(padding ? hit === chrome : hit.isDescendant(of: terminal))
        try send(.leftMouseDown, at: point, in: chrome, modifiers: modifiers)
        try send(.leftMouseUp, at: point, in: chrome, modifiers: modifiers)
    }

    func dragWord(in terminal: LocalProcessTerminalView) throws {
        let cell = try #require(terminal.cellDimension)
        let y = terminal.bounds.maxY - cell.height / 2
        let start = NSPoint(x: 0.5 * cell.width, y: y)
        let end = NSPoint(x: 5.5 * cell.width, y: y)
        try Self.send(.leftMouseDown, at: start, in: terminal)
        try Self.send(.leftMouseDragged, at: end, in: terminal)
        try Self.send(.leftMouseUp, at: end, in: terminal)
    }

    private static func send(
        _ kind: NSEvent.EventType, at point: NSPoint, in view: NSView,
        modifiers: NSEvent.ModifierFlags = []
    ) throws {
        let window = try #require(view.window)
        let event = try #require(
            NSEvent.mouseEvent(
                with: kind, location: view.convert(point, to: nil), modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        window.sendEvent(event)
    }
}

extension TerminalHostedAccessibilityTests {
    @Test
    func hostedMarginRoutesTypingToTheHitPane() async throws {
        let fixture = try HostedTerminal()
        defer { fixture.close() }
        let right = try await fixture.split()
        try #require(try right.element.isFocused)
        // Exercise the window override only on passive chrome. Native clicks and
        // divider tracking remain part of the foreground journey.
        try fixture.host.checkIsolation()
        try PaneClickFixture.click(fixture.left.terminal, padding: true)
        try fixture.host.checkIsolation()
        try await fixture.submit("margin", to: fixture.left, expecting: ["margin"])
        fixture.expectReplies([], in: right)
    }
}
