import AppKitTesting
import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func renamedTabKeepsItsLabelAcrossShellTitlesAndPaneFocus() async throws {
        let (app, controller, window) = try AppFixture(
            directoryTitleFixture, directoryTitlePolling: .init(isUnoccluded: { _ in true })
        ).openWindow()
        let original = controller.terminal
        controller.simulateTerminalTitle("Primary")
        _ = try app.splitRight(in: controller)
        controller.simulateTerminalTitle("Secondary")

        try await app.editTabTitle("  Review  ", window: window)
        #expect(window.tab.title == "Review")
        #expect(window.accessibilityTitle() == "Review")
        let titlebar = try #require(window.titlebarAccessoryViewControllers.first)
        #expect(textValues(in: titlebar.view).contains("Review"))

        try receiveDirectoryBurst("etc", in: controller.terminal)
        await drainTerminalCallbacks()
        controller.simulateTerminalTitle("New logs")
        #expect(window.title == "Review" && window.tab.toolTip == "/private/etc")
        try #require(window.makeFirstResponder(original))
        #expect(window.tab.title == "Review" && window.tab.toolTip == "/private/tmp")
        #expect(window.accessibilityTitle() == "Review")
    }

    @Test
    func cancelPreservesTheNameAndClearingFollowsTheLatestAutomaticTitle() async throws {
        let (app, controller, window) = try AppFixture(ProgramBadgeFixture.shell).openWindow()
        try await app.editTabTitle("Build", window: window)
        try await app.editTabTitle("Tests", choosing: "Cancel", window: window)
        #expect(window.tab.title == "Build")
        #expect(window.tab.attributedTitle?.string == "Build")
        #expect(window.accessibilityTitle() == "Build")

        controller.simulateTerminalTitle("Compiler")
        #expect(window.tab.attributedTitle?.string == "Build")
        try await app.editTabTitle("   ", window: window)
        #expect(window.tab.title == "Compiler")
        #expect(window.tab.attributedTitle?.string == "Compiler")
        #expect(window.accessibilityTitle() == "Compiler")
        controller.simulateTerminalTitle("Linker")
        await drainTerminalCallbacks()
        #expect(window.tab.title == "Linker")
        #expect(window.tab.attributedTitle?.string == "Linker")
        #expect(window.accessibilityTitle() == "Linker")
    }

    @Test
    func standaloneRenamedTabShowsRealShellExitStatus() async throws {
        let (app, controller, window) = try AppFixture(shellFixture("IFS= read -r command; exit 7"))
            .openWindow()
        try await app.editTabTitle("Build", window: window)
        #expect(window.tabGroup?.isTabBarVisible != true)
        let exitTitle = "Moon Rabbit — Shell exited (status 7)"
        controller.simulateTerminalTitle(exitTitle)
        try window.expectCenteredWindowTitle("Build")
        controller.simulateTerminalTitle("Waiting")

        controller.terminal.send(txt: "finish\n")
        try await waitFor("the active shell to exit") { !controller.terminal.process.running }
        try await waitFor("the exit status to reach the tab") { window.tab.toolTip == exitTitle }
        #expect(window.tab.title == "Build")
        #expect(window.accessibilityTitle() == "Build")
        try window.expectCenteredWindowTitle(
            "Build – Shell exited (status 7)", truncating: .byTruncatingHead)
    }

    @Test
    func namingAFailedShellKeepsItsLaunchFailureVisible() async throws {
        let (app, controller, window) = try AppFixture(ProgramBadgeFixture.shell).openWindow()
        controller.simulateLaunchFailure()
        try await app.editTabTitle("Logs", window: window)
        #expect(window.tab.title == "Logs")
        try window.expectCenteredWindowTitle(
            "Logs – Shell launch failed", truncating: .byTruncatingHead)
    }

    @Test
    func windowMenuDistinguishesRenamedWindowsInTheSameDirectory() async throws {
        let (app, _, first) = try AppFixture(ProgramBadgeFixture.shell).openWindow()
        try await app.editTabTitle("Build task", window: first)
        let second = try #require(app.open(.newWindow, in: first).window)
        try #require(second !== first)
        second.makeKeyAndOrderFront(nil)
        try await app.editTabTitle("Test task", window: second)
        let menu = try #require(app.application.windowsMenu)
        menu.update()
        #expect(menu.item(withTitle: "Build task") != nil)
        #expect(menu.item(withTitle: "Test task") != nil)

        try await app.editTabTitle("", window: second)
        menu.update()
        #expect(menu.item(withTitle: "Build task") != nil)
        #expect(menu.item(withTitle: "Test task") == nil)
        #expect(menu.item(withTitle: "tmp") != nil)
    }

    @Test
    func renamingKeepsTheInitialNameWhileTheShellUpdatesItsTitle() async throws {
        let (app, controller, window) = try AppFixture(ProgramBadgeFixture.shell).openWindow()
        controller.simulateTerminalTitle("Compiling")
        try await app.editTabTitle("Review", choosing: "Cancel", window: window) { initial in
            #expect(initial == "Compiling")
            #expect(window.accessibilityTitle() == "Compiling")
            controller.simulateTerminalTitle("Finished")
            await drainTerminalCallbacks()
            #expect(window.accessibilityTitle() == "Finished")
        }
        #expect(window.accessibilityTitle() == "Finished")
        #expect(window.accessibilityFocusedUIElement as? NSView === controller.terminal)
    }

    @Test
    func tabMenuRetargetsOneRenameItemWithoutRevealingHiddenWindows() throws {
        let delegate = TerminalApplicationDelegate(
            launchPlan: .emptyScript, defaults: AppFixture.isolatedDefaults(),
            makeSession: CompositionSessions().make)
        delegate.observeTabMenus()
        let first = try #require(delegate.makeTerminalTab(nil).terminalWindow).scoped()
        let second = try #require(delegate.makeTerminalTab(nil).terminalWindow).scoped()
        let firstHost = try AppKitHost(window: first).scoped()
        let secondHost = try AppKitHost(window: second).scoped()
        let menu = NSMenu()
        let move = menu.addItem(
            withTitle: "Move", action: #selector(NSWindow.moveTabToNewWindow(_:)), keyEquivalent: ""
        )
        for window in [first, first, second] {
            move.target = window
            try window.checkHiddenTabMenu(menu, move: move, delegate: delegate)
            try firstHost.checkIsolation()
            try secondHost.checkIsolation()
        }
        try first.checkMissingTabTarget(menu, move: move, delegate: delegate)
    }
}

extension AppFixture {
    func editTabTitle(
        _ title: String, choosing button: String = "Rename", window: NSWindow,
        whileEditing: (String) async -> Void = { _ in }
    ) async throws {
        let menu = try #require(application.windowsMenu)
        let item = try #require(menu.item(withTitle: "Rename Tab…"))
        menu.update()
        try #require(item.isEnabled)
        try #require(delegate.activeController?.window === window)
        try dispatch(item)
        let initialTitle = window.title
        try await waitFor("the tab naming sheet to attach") { window.attachedSheet != nil }
        let sheet = try #require(window.attachedSheet)
        menu.update()
        #expect(!item.isEnabled)
        try await waitFor("the focused tab name editor") { sheet.firstResponder is NSTextView }
        let editor = try #require(sheet.firstResponder as? NSTextView)
        let content = try #require(sheet.contentView)
        await whileEditing(editor.string)
        try sheet.expectRenameInstructions(initialTitle: initialTitle, editor: editor)
        editor.insertText(
            title, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        try accessibleAlertButton(button, in: content).performClick(nil)
        try await waitFor("the tab naming sheet to close") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
    }
}

extension NSWindow {
    fileprivate func expectRenameInstructions(initialTitle: String, editor: NSTextView) throws {
        let text = staticTextValues(in: self)
        #expect(text.contains("Rename Tab"))
        #expect(text.contains("Leave the name blank to use the automatic title."))
        let field = try #require(initialFirstResponder as? NSTextField)
        #expect(field.currentEditor() === editor)
        #expect(field.cell?.accessibilityRole() == .textField)
        #expect(field.accessibilityLabel() == "Tab name")
        #expect(field.accessibilityValue() == initialTitle)
        #expect(!field.visibleRect.isEmpty)
    }

    fileprivate func checkMissingTabTarget(
        _ menu: NSMenu, move: NSMenuItem, delegate: TerminalApplicationDelegate
    ) throws {
        delegate.selectWindow(self)
        let previous = try #require(menu.item(withTitle: "Rename Tab…"))
        try #require(delegate.tabRenameTarget(for: delegate.makeRenameTabItem()) === self)
        move.target = nil
        NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: menu)
        #expect(menu.items == [move])
        #expect(delegate.tabRenameTarget(for: previous) == nil)
    }

    fileprivate func checkHiddenTabMenu(
        _ menu: NSMenu, move: NSMenuItem, delegate: TerminalApplicationDelegate
    ) throws {
        NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: menu)
        let item = try #require(menu.item(withTitle: "Rename Tab…"))
        #expect(menu.items == [item, move])
        #expect(delegate.tabRenameTarget(for: item) === self)
        menu.update()
        #expect(!item.isEnabled && !item.isAccessibilityEnabled())
        let action = try #require(item.action)
        try #require(NSApplication.shared.sendAction(action, to: item.target, from: item))
        #expect(attachedSheet == nil)
    }
}
