// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    // Tab order, Find's owner, and the expected destination. Nil keeps the editor.
    @Test(
        arguments: [
            ([false], 0, nil), ([true], 0, 0), ([true, true, true], 1, 2),
            ([true, false, false], 1, 0), ([false, true, true], 2, 1),
        ] as [([Bool], Int, Int?)])
    func jumpFromFind(waiting: [Bool], from: Int, to: Int?) async throws {
        let (app, tabs, windows) = try await prepareTabs(waiting, from: from)
        let field = try searchForQ(in: tabs[from], app: app)
        let editor = try #require(field.currentEditor())
        try app.press(.jumpToAgent, in: windows[from])
        guard let to else {
            #expect(windows[from].firstResponder === editor)
            try app.type(.x, in: editor)
            #expect(field.stringValue == "qx")
            return
        }
        if tabs.count > 1 {
            await drainTerminalCallbacks()
            #expect(windows[from].tabGroup?.selectedWindow === windows[to])
        }
        #expect(field.stringValue == "q")
        let terminal = tabs[to].terminal
        #expect(windows[to].firstResponder === terminal)
        #expect(windows[to].accessibilityFocusedUIElement as? NSView === terminal)
        try app.type(.x, .enter, in: terminal)
        try await ProgramBadgeFixture.expectReplies(["x"], in: terminal)
        #expect(field.stringValue == "q")
        #expect(windows[to].firstResponder === terminal)
        #expect(windows[to].accessibilityFocusedUIElement as? NSView === terminal)
    }

    private func prepareTabs(
        _ waiting: [Bool], from: Int
    ) async throws -> (AppFixture, [TerminalWindowController], [NSWindow]) {
        let (app, first, initial) = try AppFixture(ProgramBadgeFixture.shell).openWindow()
        var tabs = [first]
        var windows: [NSWindow] = [initial]
        for index in waiting.indices.dropFirst() {
            let tab = try app.open(.newTab, in: windows[index - 1])
            tabs.append(tab)
            windows.append(try #require(tab.window))
        }
        if tabs.count > 1 {
            try #require(initial.tabGroup?.windows == windows)
            for index in waiting.indices where waiting[index] {
                tabs[index].terminal.send(txt: "blocked\n")
            }
            try await eventually(tabs.map(\.needsInput), equals: waiting)
            windows[from].revealTerminalTab()
        } else if waiting[from] {
            first.terminal.send(txt: "blocked\n")
            try await initial.awaitIndicator("Needs Input")
        }
        return (app, tabs, windows)
    }

    @Test
    func jumpUsesThePaneFocusedAfterMenuValidation() async throws {
        let (app, _, window, left, right) = try AppFixture(ProgramBadgeFixture.shell)
            .openSplit()
        left.send(txt: "blocked\n")
        right.send(txt: "blocked\n")
        try await window.awaitIndicator("Needs Input · Both panes")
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
        try app.press(.find, in: window)
        let bar = try activeFindBar(in: controller.terminal)
        let field = try #require(findSearchField(in: bar))
        let editor = try #require(field.currentEditor())
        try #require(window.firstResponder === editor)
        editor.selectAll(nil)
        try app.type(.q, in: editor)
        try #require(field.stringValue == "q")
        return field
    }
}
