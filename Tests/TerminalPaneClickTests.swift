// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [SplitDirection.right, .below], [false, true])
    func clickingSplitPaneRoutesTypingOnlyToItsChild(direction: SplitDirection, padding: Bool)
        async throws
    {
        let fixture = PaneClickFixture().scoped()
        let (controller, window) = try fixture.app.firstWindow()
        let first = controller.terminal
        let second = try await fixture.split(direction, in: controller)
        try fixture.app.press(.focusOtherPane, in: window)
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
        let fixture = PaneClickFixture().scoped()
        let (controller, window) = try fixture.app.firstWindow()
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
        let fixture = PaneClickFixture().scoped()
        let (controller, window) = try fixture.app.firstWindow()
        let first = controller.terminal
        let second = try await fixture.split(.right, in: controller)
        let field = try enterFindQuery("ready", in: second, app: fixture.app)
        let controls = try activeFindBar(in: second)
        let split = try #require(second.superview?.superview as? TerminalSplitView)
        try fixture.app.press(.focusOtherPane, in: window)
        try #require(window.firstResponder === first)
        window.contentView?.layoutSubtreeIfNeeded()
        for view in [field, controls] as [NSView] {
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
        let fixture = PaneClickFixture().scoped()
        let (controller, window) = try fixture.app.firstWindow()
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
        let fixture = PaneClickFixture().scoped()
        let (controller, window) = try fixture.app.firstWindow()
        let first = controller.terminal
        let second = try await fixture.split(.right, in: controller)
        for pane in [first, second] {
            pane.feed(text: "\u{1b}[?1002h\u{1b}[?1006h")
            try #require(pane.session.machine.wheelReport(lines: 1, column: 0, row: 0) != nil)
        }
        let firstSends = first.process.sendCount
        let secondSends = second.process.sendCount
        let revision = first.session.inputRevision
        try PaneClickFixture.click(first, padding: false, reports: true)
        #expect(window.firstResponder === first)
        #expect(first.session.inputRevision == revision + 2)
        try await eventually(first.process.sendCount == firstSends + 2)
        #expect(second.process.sendCount == secondSends)
        try PaneClickFixture.click(second, padding: true)
        #expect(window.firstResponder === second)
        await drainTerminalCallbacks()
        #expect(first.process.sendCount == firstSends + 2)
        #expect(second.process.sendCount == secondSends)
    }
}

@MainActor
struct PaneClickFixture: TestFixture {
    let app: AppFixture
    private let board = NSPasteboard.withUniqueName()
    private let input = FindInput(prompt: "ready")

    init() {
        let activity = TerminalCopyActivity(
            defaults: AppFixture.isolatedDefaults(), pasteboard: board)
        app = AppFixture(input.shell) { [board] in
            let session = PrismSession(frame: $0, clipboardPasteboard: board)
            session.terminal.recordCopy(with: activity)
            return session
        }
    }

    func close() {
        app.close()
        board.releaseGlobally()
    }

    func split(_ direction: SplitDirection, in controller: TerminalWindowController)
        async throws -> PrismTerminalView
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
        _ first: PrismTerminalView, _ second: PrismTerminalView,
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

    static func click(
        _ terminal: NSView, padding: Bool, modifiers: NSEvent.ModifierFlags = [],
        reports: Bool = false
    ) throws {
        let chrome = try #require(terminal.superview as? TerminalPaneChrome)
        let content = try #require(terminal.window?.contentView)
        let x = padding ? terminal.frame.minX / 2 : terminal.frame.midX
        let point = NSPoint(x: x, y: terminal.frame.midY)
        let hit = try #require(content.hitTest(chrome.convert(point, to: content.superview)))
        try #require(padding ? hit === chrome : hit.isDescendant(of: terminal))
        let up = try event(.leftMouseUp, at: point, in: chrome, modifiers: modifiers)
        let down = try event(.leftMouseDown, at: point, in: chrome, modifiers: modifiers)
        // Only a local NSTextView selection consumes the up inside mouseDown.
        if !padding && !reports { NSApp.postEvent(up, atStart: true) }
        chrome.window?.sendEvent(down)
        if padding || reports { chrome.window?.sendEvent(up) }
    }

    func dragWord(in terminal: PrismTerminalView) throws {
        let layout = try #require(terminal.layoutManager)
        let container = try #require(terminal.textContainer)
        layout.ensureLayout(for: container)
        let rect = layout.boundingRect(forGlyphRange: NSRange(0..<5), in: container)
        let start = NSPoint(x: rect.minX + 1, y: rect.midY)
        let end = NSPoint(x: rect.maxX - 1, y: rect.midY)
        let down = try Self.event(.leftMouseDown, at: start, in: terminal)
        NSApp.postEvent(try Self.event(.leftMouseUp, at: end, in: terminal), atStart: true)
        NSApp.postEvent(try Self.event(.leftMouseDragged, at: end, in: terminal), atStart: true)
        terminal.window?.sendEvent(down)
    }

    private static func event(
        _ kind: NSEvent.EventType, at point: NSPoint, in view: NSView,
        modifiers: NSEvent.ModifierFlags = []
    ) throws -> NSEvent {
        let window = try #require(view.window)
        let event = try #require(
            NSEvent.mouseEvent(
                with: kind, location: view.convert(point, to: nil), modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        return event
    }
}

extension TerminalHostedAccessibilityTests {
    @Test
    func hostedMarginRoutesTypingToTheHitPane() async throws {
        let fixture = try HostedTerminal().scoped()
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
