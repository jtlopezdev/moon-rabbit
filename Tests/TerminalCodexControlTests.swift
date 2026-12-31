// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func staleSourceMenusAndNavigationCannotReplaceTheCurrentResult() async throws {
        let pair = try makeCodexPair()
        try await pair.openSequence()
        let menu = try pair.sourceMenu()
        let visit = try #require(pair.panel?.visit)
        let original = try #require(visit.reader)
        let next = try #require(visibleDraftButton("Next", in: original.view))
        let done = try #require(visibleDraftButton("Done", in: original.view))
        let current = try await pair.inspect(
            .next, .run(1, "c", 2, "B", then: (true, 1)))
        try #require(next.window == nil && done.window == nil)
        try menu.choose("Your lines")
        #expect(visit.selectedView === current)
        next.performClick(nil)
        #expect(visit.selectedView === current && visit.hasNext)
        done.performClick(nil)
        try #require(visit.selectedView === current && visit.isCurrent)
        try await pair.inspect(.next, .run(1, "c", 3, "C"))
        try await pair.finishCheck()
    }

    @Test
    func askRequiresTheSameResultSelectionAtMouseDownAndDispatch() async throws {
        let pair = try makeCodexPair()
        try await activateTestWindow(pair.window)
        try await pair.openSequence()
        let previous = try #require(pair.panel?.visit?.selectedView)
        let button = try #require(pair.window.titlebar.ask)
        let selected = NSRange(location: 2, length: 1)
        let press = DelayedSelectionPress()
        try press.click(button) { previous.setSelectedRange(selected) }
        try #require(pair.app.delegate.readers.drafts.count == 1)
        try #require(pair.panel?.visit?.selectedView === previous)
        try #require(previous.selectedRange() == selected)
        await drainTerminalCallbacks()
        try press.click(button) {}
        let question = try #require(pair.app.delegate.readers.drafts.last?.sharing)
        #expect(question.excerpt.text == "B")
        #expect(question.lastQueued == nil && question.question.currentEditor() != nil)
        try await pair.verifyInput()
    }
}

extension CodexPairFixture {
    func openSequence() async throws {
        try await pair()
        let draft = try ask()
        let command = CodexReply.Command(item: "c", command: "./test", output: "A\nB\nC", exit: 0)
        try await turn(1, draft, "Which rows?", .init([command], "Run 1 `A`\nRun 1 `B`\nRun 1 `C`"))
        try await inspect(.check, .run(1, "c", 1, "A", then: (true, 1)))
    }
}

/// Deliver a local mouse pair to the native control. Interpose the change
/// immediately before forwarding its action, still inside mouse tracking.
@MainActor
private final class DelayedSelectionPress: NSObject {
    private var forward: (() -> Void)?

    func click(_ button: NSButton, changing: @escaping () -> Void) throws {
        let window = try #require(button.window)
        button.superview?.layoutSubtreeIfNeeded()
        try #require(window.isKeyWindow && !button.visibleRect.isEmpty)
        let target = try #require(button.target)
        let action = try #require(button.action)
        let down = try mouse(.leftMouseDown, over: button, in: window)
        let up = try mouse(.leftMouseUp, over: button, in: window)
        forward = {
            changing()
            #expect(button.sendAction(action, to: target))
        }
        button.target = self
        button.action = #selector(deliver)
        defer {
            button.target = target
            button.action = action
            forward = nil
        }
        NSApp.postEvent(up, atStart: true)
        button.mouseDown(with: down)
        try #require(forward == nil, "Mouse release at \(down.locationInWindow) in \(button.frame)")
    }

    @objc private func deliver() {
        forward?()
        forward = nil
    }

    private func mouse(_ type: NSEvent.EventType, over button: NSButton, in window: NSWindow)
        throws -> NSEvent
    {
        let center = NSPoint(x: button.bounds.midX, y: button.bounds.midY)
        return try #require(
            NSEvent.mouseEvent(
                with: type, location: button.convert(center, to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0,
                clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1))
    }
}
