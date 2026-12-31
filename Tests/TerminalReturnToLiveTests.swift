// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func returnToLiveResumesOutputWithoutChangingSelectionOrTyping() async throws {
        let fixture = ClearScrollbackFixture()
        let app = AppFixture(fixture.plan)
        defer {
            app.close()
            try? FileManager.default.removeItem(at: fixture.gate)
        }
        let (controller, window) = try app.firstWindow()
        app.selectMenuSource(window)
        let first = controller.terminal
        let second = try app.splitRight(in: controller)
        try await eventually([first, second].allSatisfy { self.showsTail(in: $0) })
        first.session.scroll(by: .max)
        let sent = [first.session.inputRevision, second.session.inputRevision]
        try revealTailAfterFind(in: second, app: app)
        #expect(first.visibleRowsText(0..<1) == ["archive-marker"])
        try Data().write(to: fixture.gate)
        try await waitFor("new output to be visible without typing") {
            self.showsTail("new-live-tail", in: second)
                && first.session.scrollbackExportData().contains(Data("new-live-tail".utf8))
        }
        #expect(first.visibleRowsText(0..<1) == ["archive-marker"])
        #expect([first.session.inputRevision, second.session.inputRevision] == sent)
    }

    private func showsTail(_ line: String = "live-tail", in pane: PrismTerminalView) -> Bool {
        pane.visibleLines.contains(line)
    }

    private func revealTailAfterFind(in pane: PrismTerminalView, app: AppFixture) throws {
        let before = pane.session.scrollbackExportData()
        let field = try enterFindQuery("archive-marker", in: pane, app: app)
        let editor = try #require(field.currentEditor() as? NSTextView)
        try #require(pane.session.isScrolledBack)
        let item = try app.returnItem()
        try app.expectReturnBlocked(item)
        try app.type(.escape, in: editor)
        try #require(pane.visibleRowsText(0..<1) == ["archive-marker"])
        try #require(pane.selectedPlainText == "archive-marker")

        let menu = try #require(item.menu)
        menu.update()
        try #require(item.isEnabled && item.isAccessibilityEnabled())
        menu.performActionForItem(at: menu.index(of: item))
        #expect(pane.window?.firstResponder === pane)
        #expect(showsTail(in: pane) && !pane.session.isScrolledBack)
        #expect(
            pane.session.captureReading(.selection, byteLimit: 32) == .retained("archive-marker"))
        #expect(pane.selectedPlainText == "archive-marker")
        #expect(pane.session.scrollbackExportData() == before)
        try app.expectReturnBlocked(item)
        #expect(!pane.session.isScrolledBack)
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
        app.selectMenuSource(window)
        try await waitFor("scrollable history") { self.showsTail(in: pane) }
        pane.session.scroll(by: .max)
        let item = try app.returnItem()
        try #require(item.isEnabled)
        try app.checkUtilityWindowBlocksReturn(from: window, item: item)
        #expect(pane.session.machine.scrolledBack == pane.session.machine.historyCount)
        try Data("alternate".utf8).write(to: fixture.gate, options: .atomic)
        try await eventually(pane.visibleRowsText(0..<1), equals: ["alternate marker"])
        let sent = pane.session.inputRevision
        let following = !pane.session.isScrolledBack
        try app.expectReturnBlocked(item)
        #expect(!pane.session.isScrolledBack == following)
        #expect(pane.visibleRowsText(0..<1) == ["alternate marker"])
        #expect(pane.session.inputRevision == sent)
    }

    @Test
    func returnToLiveCanRevealTheFinalOutput() async throws {
        let (app, terminal) = try AppFixture(promptHistory).openTerminal()
        app.selectMenuSource(try #require(terminal.window))
        try await terminal.waitForPromptHistory()
        try await terminal.sendLine(
            "exit", until: terminal.session.machine.phase == .ended(.exited(0)))
        terminal.session.scroll(by: .max)
        let item = try app.returnItem()
        try #require(item.isEnabled)
        try app.performHistoryItem(item.title)
        #expect(showsTail("history-ready", in: terminal))
        #expect(terminal.session.hasScrollableHistory)
    }
}

extension AppFixture {
    fileprivate func checkUtilityWindowBlocksReturn(from window: NSWindow, item: NSMenuItem) throws
    {
        let panel = NSPanel()
        delegate.windowSelection = {
            TerminalWindowSelection(key: panel, main: window, ordered: [panel, window])
        }
        defer { selectMenuSource(window) }
        try expectReturnBlocked(item)
    }

    fileprivate func returnItem() throws -> NSMenuItem {
        let view = try #require(application.mainMenu?.item(withTitle: "View")?.submenu)
        view.update()
        return try #require(view.item(withTitle: "Return to Live"))
    }

    fileprivate func expectReturnBlocked(_ item: NSMenuItem) throws {
        item.menu?.update()
        #expect(!item.isEnabled)
        try dispatch(item)
    }
}
