import AppKit
import Carbon.HIToolbox
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func accessibilityPressOnNativeTabRestoresItsFocusedPane() async throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let window = try #require(first.window)
        let right = try app.splitRight(in: first)
        let second = try openShortcutTab(after: window, in: app)
        let secondWindow = try #require(second.window)
        try #require(secondWindow.accessibilityFocusedUIElement as? NSView === second.terminal)

        first.simulateTerminalTitle("Background build")
        await drainTerminalCallbacks()
        #expect(window.tab.attributedTitle?.string == "Background build")
        #expect(window.tab.title == "Background build")
        try await app.selectOtherNativeTab(window)
        try expectCenteredWindowTitle("Background build", in: window)
        #expect(window.accessibilityFocusedUIElement as? NSView === right)

        try await app.selectOtherNativeTab(secondWindow)
        #expect(secondWindow.accessibilityFocusedUIElement as? NSView === second.terminal)
    }

    @Test
    func numberedTabShortcutsUseTheCurrentNativeTabOrder() async throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first?.window)
        let second = try #require(openShortcutTab(after: first, in: app).window)
        let third = try #require(openShortcutTab(after: second, in: app).window)
        let group = try #require(third.tabGroup)
        try #require(group.windows.count == 3)
        let moved = try #require(group.windows.last)
        group.insertWindow(moved, at: 0)
        let ordered = group.windows
        try #require(ordered.first === moved)
        let selected = try #require(group.selectedWindow)

        try app.press("1", keyCode: UInt16(kVK_ANSI_1), in: selected)
        try await waitFor("Command-1 to select the first displayed tab") {
            group.selectedWindow === ordered[0]
        }
        try app.press("2", keyCode: UInt16(kVK_ANSI_2), in: ordered[0])
        try await waitFor("Command-2 to select the second displayed tab") {
            group.selectedWindow === ordered[1]
        }
        try app.press("9", keyCode: UInt16(kVK_ANSI_9), in: ordered[1])
        try await waitFor("Command-9 to select the last displayed tab") {
            group.selectedWindow === ordered.last
        }
    }

    @Test
    func tabShortcutValidationStaysWithinAnAvailableNativeGroup() async throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first?.window)
        let second = try #require(openShortcutTab(after: first, in: app).window)
        let windowMenu = try #require(app.application.windowsMenu)
        let menu = try #require(windowMenu.item(withTitle: "Select Tab")?.submenu)
        let firstTab = try #require(menu.items.first { $0.keyEquivalent == "1" })
        let absentTab = try #require(menu.items.first { $0.keyEquivalent == "3" })

        menu.update()
        #expect(firstTab.isEnabled && !absentTab.isEnabled)
        let alert = NSAlert()
        alert.beginSheetModal(for: second, completionHandler: nil)
        let sheet = try #require(second.attachedSheet)
        defer { if second.attachedSheet === sheet { second.endSheet(sheet) } }
        menu.update()
        #expect(!firstTab.isEnabled)
        second.endSheet(sheet)
        try await waitFor("the sheet to close") { second.attachedSheet == nil }
        try app.press("n", keyCode: UInt16(kVK_ANSI_N), in: second)
        let independent = try #require(app.delegate.controllers.last?.window)
        independent.makeKeyAndOrderFront(nil)
        try #require(
            independent !== second && app.delegate.activeController?.window === independent)
        menu.update()
        #expect(!firstTab.isEnabled)
    }

    @Test(arguments: [false, true])
    func numberedTabShortcutDoesNotSendKeysToEitherChild(kitty: Bool) async throws {
        let app = AppFixture(numberedTabInputShell(kitty: kitty))
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        let window = try #require(first.window)
        let second = try openShortcutTab(after: window, in: app)
        let terminals = [first.terminal, second.terminal]
        try await waitFor("both keyboard fixtures to be ready") {
            terminals.allSatisfy { shortcutOutput($0).contains("tab-shortcut-ready") }
        }
        let group = try #require(window.tabGroup)
        group.insertWindow(window, at: 0)
        second.window?.makeKeyAndOrderFront(nil)

        try app.type("1", keyCode: UInt16(kVK_ANSI_1), in: second.terminal, modifiers: .command)
        try await waitFor("physical key equivalent to activate the destination") {
            group.selectedWindow === window
        }
        try app.type(
            "1", keyCode: UInt16(kVK_ANSI_1), in: first.terminal, modifiers: .command,
            eventType: .keyUp)
        for terminal in terminals { terminal.send(txt: "probe\n") }
        try await waitFor("both children to report their received bytes") {
            terminals.allSatisfy { shortcutOutput($0).contains("shortcut-bytes:") }
        }
        #expect(
            terminals.allSatisfy { shortcutOutput($0).contains("shortcut-bytes:70726f6265:done") })
    }

    private func openShortcutTab(after window: NSWindow, in app: AppFixture) throws
        -> TerminalWindowController
    {
        let count = app.delegate.controllers.count
        try app.press("t", keyCode: UInt16(kVK_ANSI_T), in: window)
        try #require(app.delegate.controllers.count == count + 1)
        return try #require(app.delegate.controllers.last)
    }

    private func shortcutOutput(_ terminal: LocalProcessTerminalView) -> String {
        String(decoding: terminal.getBufferAsData(), as: UTF8.self)
    }

    private func numberedTabInputShell(kitty: Bool) -> ShellLaunchPlan {
        let keyboardMode = kitty ? #"printf '\033[>31u'"# : ""
        return shellFixture(
            #"""
            /bin/stty raw -echo || exit 1
            \#(keyboardMode)
            printf 'tab-shortcut-ready\r\n'
            IFS= read -r input || exit 1
            bytes=$(printf '%s' "$input" | /usr/bin/od -An -v -tx1 | /usr/bin/tr -d '[:space:]')
            printf 'shortcut-bytes:%s:done\r\n' "$bytes"
            """#)
    }
}
