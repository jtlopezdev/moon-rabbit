import AppKit
import AppKitTesting
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func renamedTabKeepsItsLabelAcrossShellTitlesAndPaneFocus() async throws {
        let app = AppFixture(
            directoryTitleFixture, directoryTitlePolling: .init(isUnoccluded: { _ in true }))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let original = controller.terminal
        controller.simulateTerminalTitle("Primary")
        _ = try app.splitRight(in: controller)
        controller.simulateTerminalTitle("Secondary")

        try await editTabTitle("  Review  ", in: app, window: window)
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
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try await editTabTitle("Build", in: app, window: window)
        try await editTabTitle("Tests", choosing: "Cancel", in: app, window: window)
        #expect(window.tab.title == "Build")
        #expect(window.tab.attributedTitle?.string == "Build")
        #expect(window.accessibilityTitle() == "Build")

        controller.simulateTerminalTitle("Compiler")
        #expect(window.tab.attributedTitle?.string == "Build")
        try await editTabTitle("   ", in: app, window: window)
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
        let app = AppFixture(shellFixture("IFS= read -r command; exit 7"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try await editTabTitle("Build", in: app, window: window)
        #expect(window.tabGroup?.isTabBarVisible != true)
        let exitTitle = "Moon Rabbit — Shell exited (status 7)"
        controller.simulateTerminalTitle(exitTitle)
        try expectCenteredWindowTitle("Build", in: window)
        controller.simulateTerminalTitle("Waiting")

        controller.terminal.send(txt: "finish\n")
        try await waitFor("the active shell to exit") { !controller.terminal.process.running }
        try await waitFor("the exit status to reach the tab") { window.tab.toolTip == exitTitle }
        #expect(window.tab.title == "Build")
        #expect(window.accessibilityTitle() == "Build")
        try expectCenteredWindowTitle(
            "Build – Shell exited (status 7)", in: window, truncating: .byTruncatingHead)
    }

    @Test
    func namingAFailedShellKeepsItsLaunchFailureVisible() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        controller.simulateLaunchFailure()
        try await editTabTitle("Logs", in: app, window: window)
        #expect(window.tab.title == "Logs")
        try expectCenteredWindowTitle(
            "Logs – Shell launch failed", in: window, truncating: .byTruncatingHead)
    }

    @Test
    func windowMenuDistinguishesRenamedWindowsInTheSameDirectory() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first?.window)
        try await editTabTitle("Build task", in: app, window: first)
        try app.press("n", keyCode: 45, in: first)
        let second = try #require(app.delegate.controllers.last?.window)
        try #require(second !== first)
        second.makeKeyAndOrderFront(nil)
        try await editTabTitle("Test task", in: app, window: second)
        let menu = try #require(app.application.windowsMenu)
        menu.update()
        #expect(menu.item(withTitle: "Build task") != nil)
        #expect(menu.item(withTitle: "Test task") != nil)

        try await editTabTitle("", in: app, window: second)
        menu.update()
        #expect(menu.item(withTitle: "Build task") != nil)
        #expect(menu.item(withTitle: "Test task") == nil)
        #expect(menu.item(withTitle: "tmp") != nil)
    }

    @Test
    func renamingKeepsTheInitialNameWhileTheShellUpdatesItsTitle() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        controller.simulateTerminalTitle("Compiling")
        try await editTabTitle("Review", choosing: "Cancel", in: app, window: window) { initial in
            #expect(initial == "Compiling")
            #expect(window.accessibilityTitle() == "Compiling")
            controller.simulateTerminalTitle("Finished")
            await drainTerminalCallbacks()
            #expect(window.accessibilityTitle() == "Finished")
        }
        #expect(window.accessibilityTitle() == "Finished")
        #expect(window.accessibilityFocusedUIElement as? NSView === controller.terminal)
    }

    func editTabTitle(
        _ title: String, choosing button: String = "Rename", in app: AppFixture, window: NSWindow,
        whileEditing: (String) async -> Void = { _ in }
    ) async throws {
        let menu = try #require(app.application.windowsMenu)
        let item = try #require(menu.item(withTitle: "Rename Tab…"))
        menu.update()
        try #require(item.isEnabled)
        try #require(app.delegate.activeController?.window === window)
        let action = try #require(item.action)
        try #require(app.application.sendAction(action, to: item.target, from: item))
        let initialTitle = window.title
        try await waitFor("the tab naming sheet to attach") { window.attachedSheet != nil }
        let sheet = try #require(window.attachedSheet)
        menu.update()
        #expect(!item.isEnabled)
        try await waitFor("the focused tab name editor") { sheet.firstResponder is NSTextView }
        let editor = try #require(sheet.firstResponder as? NSTextView)
        let content = try #require(sheet.contentView)
        await whileEditing(editor.string)
        try expectRenameInstructions(in: sheet, initialTitle: initialTitle, editor: editor)
        editor.insertText(
            title, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        try accessibleAlertButton(button, in: content).performClick(nil)
        try await waitFor("the tab naming sheet to close") { window.attachedSheet == nil }
        await drainTerminalCallbacks()
    }

    private func expectRenameInstructions(
        in sheet: NSWindow, initialTitle: String, editor: NSTextView
    ) throws {
        let text = staticTextValues(in: sheet)
        #expect(text.contains("Rename Tab"))
        #expect(text.contains("Leave the name blank to use the automatic title."))
        let field = try #require(sheet.initialFirstResponder as? NSTextField)
        #expect(field.currentEditor() === editor)
        #expect(field.cell?.accessibilityRole() == .textField)
        #expect(field.accessibilityLabel() == "Tab name")
        #expect(field.accessibilityValue() == initialTitle)
        #expect(!field.visibleRect.isEmpty)
    }
}

extension TerminalWindowTests {
    @Test
    func tabMenuRetargetsOneRenameItemWithoutRevealingHiddenWindows() throws {
        let delegate = TerminalApplicationDelegate(
            launchPlan: shellFixture(""), defaults: AppFixture.isolatedDefaults(),
            makeSession: CompositionSessions().make)
        delegate.observeTabMenus()
        let first = try #require(delegate.makeTerminalTab(nil).terminalWindow)
        defer { first.close() }
        let second = try #require(delegate.makeTerminalTab(nil).terminalWindow)
        defer { second.close() }
        let firstHost = try AppKitHost(window: first)
        defer { firstHost.close() }
        let secondHost = try AppKitHost(window: second)
        defer { secondHost.close() }
        let menu = NSMenu()
        let move = menu.addItem(
            withTitle: "Move", action: #selector(NSWindow.moveTabToNewWindow(_:)), keyEquivalent: ""
        )
        for window in [first, first, second] {
            move.target = window
            try checkHiddenTabMenu(menu, move: move, for: window, delegate: delegate)
            try firstHost.checkIsolation()
            try secondHost.checkIsolation()
        }
        try checkMissingTabTarget(menu, move: move, delegate: delegate, active: first)
    }

    private func checkMissingTabTarget(
        _ menu: NSMenu, move: NSMenuItem, delegate: TerminalApplicationDelegate, active: NSWindow
    ) throws {
        delegate.windowSelection = {
            TerminalWindowSelection(key: active, main: active, ordered: [active])
        }
        let previous = try #require(menu.item(withTitle: "Rename Tab…"))
        try #require(delegate.tabRenameTarget(for: delegate.makeRenameTabItem()) === active)
        move.target = nil
        NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: menu)
        #expect(menu.items == [move])
        #expect(delegate.tabRenameTarget(for: previous) == nil)
    }

    private func checkHiddenTabMenu(
        _ menu: NSMenu, move: NSMenuItem, for window: NSWindow,
        delegate: TerminalApplicationDelegate
    ) throws {
        NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: menu)
        let item = try #require(menu.item(withTitle: "Rename Tab…"))
        #expect(menu.items == [item, move])
        #expect(delegate.tabRenameTarget(for: item) === window)
        menu.update()
        #expect(!item.isEnabled && !item.isAccessibilityEnabled())
        let action = try #require(item.action)
        try #require(NSApplication.shared.sendAction(action, to: item.target, from: item))
        #expect(window.attachedSheet == nil)
    }
}
