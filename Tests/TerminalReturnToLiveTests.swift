// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func returnToLiveResumesOutputWithoutChangingSelectionOrTyping() async throws {
        let fixture = ClearScrollbackFixture()
        let app = AppFixture(fixture.plan)
        defer {
            app.close()
            try? FileManager.default.removeItem(at: fixture.gate)
        }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        selectMenuSource(window, in: app)
        let first = controller.terminal
        let second = try app.splitRight(in: controller)
        try await waitFor("both panes to print their history") {
            [first, second].allSatisfy { self.showsTail(in: $0) }
        }
        first.scroll(toPosition: 0)
        let sent = [first.process.sendCount, second.process.sendCount]
        try revealTailAfterFind(in: second, app: app)
        #expect(first.visibleRowsText(0..<1) == ["archive-marker"])
        try Data().write(to: fixture.gate)
        try await waitFor("new output to be visible without typing") {
            self.showsTail("new-live-tail", in: second)
                && first.getBufferAsData().contains(Data("new-live-tail".utf8))
        }
        #expect(first.visibleRowsText(0..<1) == ["archive-marker"])
        #expect([first.process.sendCount, second.process.sendCount] == sent)
    }

    private func showsTail(_ line: String = "live-tail", in pane: LocalProcessTerminalView) -> Bool
    {
        pane.visibleRowsText(0..<pane.terminalDimensions.rows).contains(line)
    }

    private func revealTailAfterFind(in pane: LocalProcessTerminalView, app: AppFixture) throws {
        let before = pane.getBufferAsData()
        let field = try enterFindQuery("archive-marker", in: pane, app: app)
        let editor = try #require(field.currentEditor() as? NSTextView)
        try #require(pane.scrollPosition < 1)
        let item = try returnItem(in: app)
        try expectReturnBlocked(item, in: app)
        try app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: editor)
        try #require(pane.visibleRowsText(0..<1) == ["archive-marker"])
        try #require(pane.getSelection() == "archive-marker")
        let menu = try #require(item.menu)
        menu.update()
        try #require(item.isEnabled && item.isAccessibilityEnabled())
        menu.performActionForItem(at: menu.index(of: item))
        #expect(pane.window?.firstResponder === pane)
        #expect(showsTail(in: pane) && pane.scrollPosition == 1)
        #expect(pane.getSelection() == "archive-marker")
        #expect(pane.getBufferAsData() == before)
        try expectReturnBlocked(item, in: app)
        #expect(pane.scrollPosition == 1)
    }

    @Test
    func returnToLiveRechecksTheKeyPaneAndDisplayedBuffer() async throws {
        let fixture = ClearScrollbackFixture()
        let app = AppFixture(fixture.plan)
        defer {
            app.close()
            try? FileManager.default.removeItem(at: fixture.gate)
        }
        let window = try #require(app.delegate.controllers.first?.window)
        let pane = try #require(app.delegate.controllers.first?.terminal)
        selectMenuSource(window, in: app)
        try await waitFor("scrollable history") { self.showsTail(in: pane) }
        pane.scroll(toPosition: 0)
        let item = try returnItem(in: app)
        try #require(item.isEnabled)
        try checkUtilityWindowBlocksReturn(from: window, in: app, item: item)
        #expect(pane.scrollPosition == 0)
        try Data("alternate".utf8).write(to: fixture.gate, options: .atomic)
        try await waitFor("the alternate screen") {
            pane.visibleRowsText(0..<1) == ["alternate marker"]
        }
        let sent = pane.process.sendCount
        let following = pane.withTerminal { !$0.userScrolling }
        try expectReturnBlocked(item, in: app)
        #expect(pane.withTerminal { !$0.userScrolling } == following)
        #expect(pane.visibleRowsText(0..<1) == ["alternate marker"])
        #expect(pane.process.sendCount == sent)
    }

    private func checkUtilityWindowBlocksReturn(
        from window: NSWindow, in app: AppFixture, item: NSMenuItem
    ) throws {
        let panel = NSPanel()
        app.delegate.windowSelection = {
            TerminalWindowSelection(key: panel, main: window, ordered: [panel, window])
        }
        defer { selectMenuSource(window, in: app) }
        try expectReturnBlocked(item, in: app)
    }

    @Test
    func returnToLiveCanRevealTheFinalOutput() async throws {
        let app = AppFixture(promptHistory)
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        selectMenuSource(try #require(terminal.window), in: app)
        try await waitForPromptHistory(in: terminal)
        terminal.send(txt: "exit\n")
        try await waitFor("the process to finish") { !terminal.process.running }
        terminal.scroll(toPosition: 0)
        let item = try returnItem(in: app)
        try #require(item.isEnabled)
        try app.performHistoryItem(item.title)
        #expect(showsTail("history-ready", in: terminal))
        #expect(terminal.canScroll)
    }

    private func returnItem(in app: AppFixture) throws -> NSMenuItem {
        let view = try #require(app.application.mainMenu?.item(withTitle: "View")?.submenu)
        view.update()
        return try #require(view.item(withTitle: "Return to Live"))
    }

    private func expectReturnBlocked(_ item: NSMenuItem, in app: AppFixture) throws {
        item.menu?.update()
        #expect(!item.isEnabled)
        let action = try #require(item.action)
        try #require(app.application.sendAction(action, to: item.target, from: item))
    }
}
