import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func shortcutCyclesWaitingTabsAndStaysPutWithNoMatch() async throws {
        let (app, _, start) = try AppFixture(statusFixture).openWindow()
        let backup = try app.openTabAndCheckIdleJump(from: start)
        backup.sendStatus("app=fixture-backup:state=blocked:kind=permission")
        let claude = try app.openWaitingWindow()
        try await eventually(backup.needsInput && claude.needsInput)
        let backupWindow = try #require(backup.window)
        let claudeWindow = try #require(claude.window)

        start.tabGroup?.selectedWindow = start
        try app.press(.jumpToAgent, in: start)
        #expect(start.tabGroup?.selectedWindow === backupWindow)
        try app.press(.jumpToAgent, in: backupWindow)
        #expect(app.application.orderedWindows.first === claudeWindow)
        try app.press(.jumpToAgent, in: claudeWindow)
        #expect(app.application.orderedWindows.first === backupWindow)
        #expect(backup.needsInput && claude.needsInput)
    }

    @Test
    func waitingPanesShareOneBadgeAndAreVisitedIndividually() async throws {
        let (app, controller, window, original, split) = try AppFixture(statusFixture).openSplit()
        original.send(txt: "app=codex:state=blocked\n")
        split.send(txt: "app=claude-code:state=blocked\n")
        try await waitFor("both panes waiting") {
            window.tab.accessoryView != nil
                && [original, split].allSatisfy { $0.sessionStatuses.first?.state == .blocked }
        }
        let badge = try #require(window.tab.accessoryView)
        try app.press(.jumpToAgent, in: window)
        #expect(window.firstResponder === original)
        try app.press(.jumpToAgent, in: window)
        #expect(window.firstResponder === split)

        split.send(txt: "app=claude-code:state=working\n")
        try await eventually(split.sessionStatuses.first?.state, equals: .working)
        #expect(controller.needsInput)
        #expect(window.tab.accessoryView === badge)
        try app.press(.jumpToAgent, in: window)
        #expect(window.firstResponder === original)
    }

    @Test(arguments: [false, true])
    func jumpRestoresTheMinimizedWindowAndFocusesTheWaitingPane(anotherTabIsSelected: Bool)
        async throws
    {
        let (app, _, start) = try AppFixture(statusFixture).openWindow()
        let waiting = try app.open(.newWindow, in: start)
        let window = try #require(waiting.window)
        let original = waiting.terminal
        let split = try app.splitRight(in: waiting)
        try await split.sendLine("app=codex:state=blocked", until: waiting.needsInput)

        try #require(window.makeFirstResponder(original))
        let selected = try anotherTabIsSelected ? app.openSibling(of: window) : window
        try app.minimize(selected)
        try await waitFor("the selected window to minimize") { selected.isMiniaturized }
        start.makeKeyAndOrderFront(nil)
        try app.press(.jumpToAgent, in: start)
        try await eventually(!selected.isMiniaturized && !window.isMiniaturized && window.isVisible)
        if anotherTabIsSelected { #expect(window.tabGroup?.selectedWindow === window) }
        #expect(window.firstResponder === split)
    }

    @Test
    func jumpWaitsForTheAppWideQuitDecision() async throws {
        let presenter = ClosePresenterFixture()
        let (app, waiting, destination) = try AppFixture(
            statusFixture, closeConfirmation: presenter.confirmation
        ).openWindow()
        waiting.sendStatus("app=codex:state=blocked")
        try await waitFor("another window requesting input") { waiting.needsInput }
        let start = try #require(app.open(.newWindow, in: destination).window)
        start.makeKeyAndOrderFront(nil)
        let jump = try #require(
            app.application.windowsMenu?.item(withTitle: "Jump to Next Needs Input"))
        jump.menu?.update()
        try #require(jump.isEnabled)
        try #require(app.delegate.requestTermination { _ in } == .terminateLater)

        try app.expectJumpBlocked(jump, from: start)
        try presenter.takeReply()(false)
        jump.menu?.update()
        #expect(jump.isEnabled)
        start.makeKeyAndOrderFront(nil)
        try app.press(.jumpToAgent, in: start)
        #expect(app.application.orderedWindows.first === destination)
    }

    @Test(arguments: [false, true])
    func jumpSkipsModalGroup(sibling: Bool) async throws {
        let (app, _, initial) = try AppFixture(statusFixture).openWindow()
        let (host, group, start, destination) = try await app.modalGroup(
            initial: initial, sibling: sibling)
        if sibling { host.revealTerminalTab() }
        host.performClose(nil)
        let sheet = try #require(host.attachedSheet)
        defer { host.endSheet(sheet, returnCode: .alertFirstButtonReturn) }
        start.makeKeyAndOrderFront(nil)
        try app.press(.jumpToAgent, in: start)
        #expect(app.application.orderedWindows.first === destination)
        #expect(host.tab.accessoryView?.accessibilityLabel() == "Needs Input")
        #expect(host.attachedSheet === sheet)
        if sibling { #expect(group?.selectedWindow === host) }
    }
}

extension AppFixture {
    fileprivate func expectJumpBlocked(_ item: NSMenuItem, from start: NSWindow) throws {
        item.menu?.update()
        #expect(!item.isEnabled)
        try dispatch(item)
        #expect(application.orderedWindows.first === start)
    }

    fileprivate func modalGroup(initial: NSWindow, sibling: Bool) async throws -> (
        NSWindow, NSWindowTabGroup?, NSWindow, NSWindow
    ) {
        if !sibling { delegate.newWindow(nil) }
        let blocked = try #require(delegate.controllers.last)
        let host = try #require(blocked.window)
        let peer = sibling ? try open(.newTab, in: host) : nil
        let group = host.tabGroup
        if sibling { try #require(group?.windows.count == 2) }
        let excluded = [blocked, peer].compactMap { $0 }
        for tab in excluded { tab.sendStatus("app=codex:state=blocked") }
        let target = try openWaitingWindow()
        let destination = try #require(target.window)
        if sibling { delegate.newWindow(nil) }
        let start = sibling ? try #require(delegate.controllers.last?.window) : initial
        // The parser publishes the episode before AppKit installs its tab badge.
        let waiting = excluded + [target]
        try await waitFor("all destinations waiting and the sheet host's badge installed") {
            waiting.allSatisfy(\.needsInput)
                && host.tab.accessoryView?.accessibilityLabel() == "Needs Input"
        }
        return (host, group, start, destination)
    }

    fileprivate func openTabAndCheckIdleJump(from start: NSWindow) throws
        -> TerminalWindowController
    {
        try press(.newTab, in: start)
        try #require(delegate.controllers.count == 2)
        let group = try #require(start.tabGroup)
        try #require(group.windows.count == 2)
        let lastTab = try #require(group.windows.last)
        group.selectedWindow = lastTab
        try #require(group.selectedWindow === lastTab)
        try press(.jumpToAgent, in: lastTab)
        #expect(group.selectedWindow === lastTab)
        #expect(application.orderedWindows.first === lastTab)
        return try #require(delegate.controllers.last)
    }

    fileprivate func openWaitingWindow() throws -> TerminalWindowController {
        delegate.newWindow(nil)
        try #require(delegate.controllers.count == 3)
        let controller = try #require(delegate.controllers.last)
        controller.sendStatus("app=claude-code:state=blocked:kind=question")
        return controller
    }

    fileprivate func openSibling(of window: NSWindow) throws -> NSWindow {
        let sibling = try #require(open(.newTab, in: window).window)
        try #require(window.tabGroup?.selectedWindow === sibling && sibling !== window)
        return sibling
    }

    fileprivate func minimize(_ window: NSWindow) throws {
        let item = try #require(application.windowsMenu?.item(withTitle: "Minimize"))
        #expect(item.keyEquivalent == "m" && item.keyEquivalentModifierMask == .command)
        let action = try #require(item.action)
        try #require(application.sendAction(action, to: window, from: item))
    }
}
