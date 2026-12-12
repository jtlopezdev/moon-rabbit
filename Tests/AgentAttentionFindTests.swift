// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func jumpFromFindReturnsInputToTheOnlyWaitingTerminal() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = controller.terminal
        terminal.send(txt: "blocked\n")
        try await awaitIndicator("Needs Input", in: window)
        let field = try searchForQ(in: controller, app: app)
        try pressJump(in: window, app: app)
        #expect(window.firstResponder === terminal)
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
        try app.type("x", keyCode: 7, in: terminal)
        try app.type("\r", keyCode: 36, in: terminal)
        try await ProgramBadgeFixture.writeLine("barrier", in: terminal)
        let rows = terminal.visibleRowsText(0..<terminal.terminalDimensions.rows)
        #expect(rows.filter { $0.hasPrefix("fixture=") } == ["fixture=<x>", "fixture=<barrier>"])
        #expect(field.stringValue == "q")
        #expect(window.firstResponder === terminal)
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
    }

    @Test
    func jumpWithoutAWaitingPaneLeavesFindEditing() throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let field = try searchForQ(in: controller, app: app)
        let editor = try #require(field.currentEditor())
        try pressJump(in: window, app: app)
        #expect(window.firstResponder === editor)
        try app.type("x", keyCode: 7, in: editor)
        #expect(field.stringValue == "qx")
    }

    @Test
    func jumpFromFindInTheMiddleTabPrefersTheNextWaitingTab() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first?.window)
        try app.press("t", keyCode: 17, in: first)
        let middle = try #require(app.delegate.controllers.last)
        let window = try #require(middle.window)
        try app.press("t", keyCode: 17, in: window)
        let last = try #require(app.delegate.controllers.last)
        let group = try #require(window.tabGroup)
        let destination = try #require(last.window)
        try #require(group.windows == [first, window, destination])
        for tab in app.delegate.controllers { tab.terminal.send(txt: "blocked\n") }
        try await waitFor("all tabs waiting") { app.delegate.controllers.allSatisfy(\.needsInput) }
        window.revealTerminalTab()
        let field = try searchForQ(in: middle, app: app)
        try pressJump(in: window, app: app)
        await drainTerminalCallbacks()
        #expect(group.selectedWindow === destination)
        #expect(destination.firstResponder === last.terminal)
        #expect(destination.accessibilityFocusedUIElement as? NSView === last.terminal)
        #expect(field.stringValue == "q")
    }

    @Test
    func jumpUsesThePaneFocusedAfterMenuValidation() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let left = controller.terminal
        let right = try app.splitRight(in: controller)
        left.send(txt: "blocked\n")
        right.send(txt: "blocked\n")
        try await awaitIndicator("Needs Input · Both panes", in: window)
        try #require(window.firstResponder === right)
        let jump = try #require(
            app.application.windowsMenu?.item(withTitle: "Jump to Next Needs Input"))
        jump.menu?.update()
        try #require(jump.isEnabled)
        let action = try #require(jump.action)
        try #require(window.makeFirstResponder(left))
        try #require(window.firstResponder === left)
        try #require(app.application.sendAction(action, to: jump.target, from: jump))
        #expect(window.firstResponder === right)
        #expect(window.accessibilityFocusedUIElement as? NSView === right)
    }

    private func searchForQ(in controller: TerminalWindowController, app: AppFixture) throws
        -> NSSearchField
    {
        let window = try #require(controller.window)
        try app.press("f", keyCode: 3, in: window)
        let bar = try activeFindBar(in: controller.terminal)
        let field = try #require(findSearchField(in: bar))
        let editor = try #require(field.currentEditor())
        try #require(window.firstResponder === editor)
        editor.selectAll(nil)
        try app.type("q", keyCode: 12, in: editor)
        try #require(field.stringValue == "q")
        return field
    }
}
