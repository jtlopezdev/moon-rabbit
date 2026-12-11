import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func shortcutCyclesWaitingTabsAndStaysPutWithNoMatch() async throws {
        let app = AppFixture(statusFixture)
        defer { app.close() }
        let start = try #require(app.delegate.controllers.first?.window)
        let backup = try openTabAndCheckIdleJump(from: start, in: app)
        sendStatus("app=fixture-backup:state=blocked:kind=permission", to: backup)
        let claude = try openWaitingWindow(app: app)
        try await waitFor("both programs requesting input") {
            backup.needsInput && claude.needsInput
        }
        let backupWindow = try #require(backup.window)
        let claudeWindow = try #require(claude.window)

        start.tabGroup?.selectedWindow = start
        try pressJump(in: start, app: app)
        #expect(start.tabGroup?.selectedWindow === backupWindow)
        try pressJump(in: backupWindow, app: app)
        #expect(app.application.orderedWindows.first === claudeWindow)
        try pressJump(in: claudeWindow, app: app)
        #expect(app.application.orderedWindows.first === backupWindow)
        #expect(backup.needsInput && claude.needsInput)
    }

    @Test
    func waitingPanesShareOneBadgeAndAreVisitedIndividually() async throws {
        let app = AppFixture(statusFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let original = controller.terminal
        let split = try app.splitRight(in: controller)
        original.send(txt: "app=codex:state=blocked\n")
        split.send(txt: "app=claude-code:state=blocked\n")
        try await waitFor("both panes waiting") {
            window.tab.accessoryView != nil
                && [original, split].allSatisfy { $0.sessionStatuses.first?.state == .blocked }
        }
        let badge = try #require(window.tab.accessoryView)
        try pressJump(in: window, app: app)
        #expect(window.firstResponder === original)
        try pressJump(in: window, app: app)
        #expect(window.firstResponder === split)

        split.send(txt: "app=claude-code:state=working\n")
        try await waitFor("focused pane resumes") {
            split.sessionStatuses.first?.state == .working
        }
        #expect(controller.needsInput)
        #expect(window.tab.accessoryView === badge)
        try pressJump(in: window, app: app)
        #expect(window.firstResponder === original)
    }

    @Test(arguments: [false, true])
    func jumpRestoresTheMinimizedWindowAndFocusesTheWaitingPane(anotherTabIsSelected: Bool)
        async throws
    {
        let app = AppFixture(statusFixture)
        defer { app.close() }
        let start = try #require(app.delegate.controllers.first?.window)
        try app.press("n", keyCode: 45, in: start)
        let waiting = try #require(app.delegate.controllers.last)
        let window = try #require(waiting.window)
        let original = waiting.terminal
        let split = try app.splitRight(in: waiting)
        split.send(txt: "app=codex:state=blocked\n")
        try await waitFor("the split requesting input") { waiting.needsInput }

        try #require(window.makeFirstResponder(original))
        let selected = try anotherTabIsSelected ? openSibling(of: window, in: app) : window
        try minimize(selected, in: app)
        try await waitFor("the selected window to minimize") { selected.isMiniaturized }
        start.makeKeyAndOrderFront(nil)
        try pressJump(in: start, app: app)
        try await waitFor("the waiting window to reopen") {
            !selected.isMiniaturized && !window.isMiniaturized && window.isVisible
        }
        if anotherTabIsSelected { #expect(window.tabGroup?.selectedWindow === window) }
        #expect(window.firstResponder === split)
    }

    @Test
    func jumpWaitsForTheAppWideQuitDecision() async throws {
        let presenter = ClosePresenterFixture()
        let app = AppFixture(statusFixture, closeConfirmation: presenter.confirmation)
        defer { app.close() }
        let waiting = try #require(app.delegate.controllers.first)
        let destination = try #require(waiting.window)
        sendStatus("app=codex:state=blocked", to: waiting)
        try await waitFor("another window requesting input") { waiting.needsInput }
        try app.press("n", keyCode: 45, in: destination)
        let start = try #require(app.delegate.controllers.last?.window)
        start.makeKeyAndOrderFront(nil)
        let jump = try #require(
            app.application.windowsMenu?.item(withTitle: "Jump to Next Needs Input"))
        jump.menu?.update()
        try #require(jump.isEnabled)
        try #require(app.delegate.requestTermination { _ in } == .terminateLater)

        try expectJumpBlocked(jump, from: start, in: app)
        try presenter.takeReply()(false)
        jump.menu?.update()
        #expect(jump.isEnabled)
        start.makeKeyAndOrderFront(nil)
        try pressJump(in: start, app: app)
        #expect(app.application.orderedWindows.first === destination)
    }

    private func expectJumpBlocked(_ item: NSMenuItem, from start: NSWindow, in app: AppFixture)
        throws
    {
        item.menu?.update()
        #expect(!item.isEnabled)
        let action = try #require(item.action)
        try #require(app.application.sendAction(action, to: item.target, from: item))
        #expect(app.application.orderedWindows.first === start)
    }

    @Test
    func jumpSkipsAWaitingPaneWithAnAttachedSheet() async throws {
        let app = AppFixture(statusFixture)
        defer { app.close() }
        let start = try #require(app.delegate.controllers.first?.window)
        app.delegate.newWindow(nil)
        let waiting = try #require(app.delegate.controllers.last)
        let waitingWindow = try #require(waiting.window)
        sendStatus("app=codex:state=blocked", to: waiting)
        let destination = try openWaitingWindow(app: app)
        let destinationWindow = try #require(destination.window)
        try await waitFor("both windows waiting") { waiting.needsInput && destination.needsInput }

        waitingWindow.performClose(nil)
        let sheet = try #require(waitingWindow.attachedSheet)
        defer { waitingWindow.endSheet(sheet, returnCode: .alertFirstButtonReturn) }
        start.makeKeyAndOrderFront(nil)
        try pressJump(in: start, app: app)
        #expect(app.application.orderedWindows.first === destinationWindow)
        #expect(waitingWindow.tab.accessoryView != nil)
    }

    @Test
    func jumpSkipsTheWaitingSiblingOfATabWithAnAttachedSheet() async throws {
        let app = AppFixture(statusFixture)
        defer { app.close() }
        let host = try #require(app.delegate.controllers.first)
        let sheetHost = try #require(host.window)
        try app.press("t", keyCode: 17, in: sheetHost)
        let sibling = try #require(app.delegate.controllers.last)
        let group = try #require(sheetHost.tabGroup)
        try #require(group.windows.count == 2)
        sendStatus("app=codex:state=blocked", to: host)
        sendStatus("app=codex:state=blocked", to: sibling)
        let destination = try openWaitingWindow(app: app)
        app.delegate.newWindow(nil)
        let start = try #require(app.delegate.controllers.last?.window)
        try await waitFor("the three destinations to be waiting") {
            host.needsInput && sibling.needsInput && destination.needsInput
        }

        sheetHost.revealTerminalTab()
        sheetHost.performClose(nil)
        let sheet = try #require(sheetHost.attachedSheet)
        defer { sheetHost.endSheet(sheet, returnCode: .alertFirstButtonReturn) }
        start.makeKeyAndOrderFront(nil)
        try pressJump(in: start, app: app)
        #expect(group.selectedWindow === sheetHost && sheetHost.attachedSheet === sheet)
        #expect(app.application.orderedWindows.first === destination.window)
    }

    private func openTabAndCheckIdleJump(from start: NSWindow, in app: AppFixture) throws
        -> TerminalWindowController
    {
        try app.press("t", keyCode: 17, in: start)
        try #require(app.delegate.controllers.count == 2)
        let group = try #require(start.tabGroup)
        try #require(group.windows.count == 2)
        let lastTab = try #require(group.windows.last)
        group.selectedWindow = lastTab
        try #require(group.selectedWindow === lastTab)
        try pressJump(in: lastTab, app: app)
        #expect(group.selectedWindow === lastTab)
        #expect(app.application.orderedWindows.first === lastTab)
        return try #require(app.delegate.controllers.last)
    }

    private func openWaitingWindow(app: AppFixture) throws -> TerminalWindowController {
        app.delegate.newWindow(nil)
        try #require(app.delegate.controllers.count == 3)
        let controller = try #require(app.delegate.controllers.last)
        sendStatus("app=claude-code:state=blocked:kind=question", to: controller)
        return controller
    }

    private func pressJump(in window: NSWindow, app: AppFixture) throws {
        try app.press("U", keyCode: 32, in: window, modifiers: [.command, .shift])
    }

    private func openSibling(of window: NSWindow, in app: AppFixture) throws -> NSWindow {
        try app.press("t", keyCode: 17, in: window)
        let sibling = try #require(app.delegate.controllers.last?.window)
        try #require(window.tabGroup?.selectedWindow === sibling && sibling !== window)
        return sibling
    }

    private func minimize(_ window: NSWindow, in app: AppFixture) throws {
        let item = try #require(app.application.windowsMenu?.item(withTitle: "Minimize"))
        #expect(item.keyEquivalent == "m" && item.keyEquivalentModifierMask == .command)
        let action = try #require(item.action)
        try #require(app.application.sendAction(action, to: window, from: item))
    }
}
