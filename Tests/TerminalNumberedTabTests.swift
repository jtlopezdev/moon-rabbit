import Carbon.HIToolbox

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func accessibilityPressOnNativeTabRestoresItsFocusedPane() async throws {
        let (app, first, window) = try AppFixture(.waitingForInput).openWindow()
        let right = try app.splitRight(in: first)
        let second = try app.open(.newTab, in: window)
        let secondWindow = try #require(second.window)
        try #require(secondWindow.accessibilityFocusedUIElement as? NSView === second.terminal)

        first.simulateTerminalTitle("Background build")
        await drainTerminalCallbacks()
        #expect(window.tab.attributedTitle?.string == "Background build")
        #expect(window.tab.title == "Background build")
        try await app.selectOtherNativeTab(window)
        try window.expectCenteredWindowTitle("Background build")
        #expect(window.accessibilityFocusedUIElement as? NSView === right)

        try await app.selectOtherNativeTab(secondWindow)
        #expect(secondWindow.accessibilityFocusedUIElement as? NSView === second.terminal)
    }

    @Test
    func numberedTabShortcutsUseTheCurrentNativeTabOrder() async throws {
        let (app, _, first) = try AppFixture(.waitingForInput).openWindow()
        let second = try #require(app.open(.newTab, in: first).window)
        let third = try #require(app.open(.newTab, in: second).window)
        let group = try #require(third.tabGroup)
        try #require(group.windows.count == 3)
        let moved = try #require(group.windows.last)
        group.insertWindow(moved, at: 0)
        let ordered = group.windows
        try #require(ordered.first === moved)
        let selected = try #require(group.selectedWindow)

        try app.press("1", keyCode: UInt16(kVK_ANSI_1), in: selected)
        try await eventually(group.selectedWindow === ordered[0])
        try app.press("2", keyCode: UInt16(kVK_ANSI_2), in: ordered[0])
        try await eventually(group.selectedWindow === ordered[1])
        try app.press("9", keyCode: UInt16(kVK_ANSI_9), in: ordered[1])
        try await eventually(group.selectedWindow === ordered.last)
    }

    @Test
    func tabShortcutValidationStaysWithinAnAvailableNativeGroup() async throws {
        let (app, _, first) = try AppFixture(.waitingForInput).openWindow()
        let second = try #require(app.open(.newTab, in: first).window)
        let windowMenu = try #require(app.application.windowsMenu)
        let menu = try #require(windowMenu.item(withTitle: "Select Tab")?.submenu)
        let firstTab = try #require(menu.items.first { $0.keyEquivalent == "1" })
        let absentTab = try #require(menu.items.first { $0.keyEquivalent == "3" })

        menu.update()
        #expect(firstTab.isEnabled && !absentTab.isEnabled)
        let sheet = try blockInput(in: second)
        menu.update()
        #expect(!firstTab.isEnabled)
        second.endSheet(sheet)
        try await waitFor("the sheet to close") { second.attachedSheet == nil }
        let independent = try #require(app.open(.newWindow, in: second).window)
        independent.makeKeyAndOrderFront(nil)
        try #require(
            independent !== second && app.delegate.activeController?.window === independent)
        menu.update()
        #expect(!firstTab.isEnabled)
    }

    @Test(arguments: [false, true])
    func numberedTabShortcutDoesNotSendKeysToEitherChild(kitty: Bool) async throws {
        let (app, first, window) = try AppFixture(numberedTabInputShell(kitty: kitty)).openWindow()
        let second = try app.open(.newTab, in: window)
        let terminals = [first.terminal, second.terminal]
        try await eventually(terminals.allSatisfy { $0.transcript.contains("tab-shortcut-ready") })
        let group = try #require(window.tabGroup)
        group.insertWindow(window, at: 0)
        let active = try #require(second.window)
        active.makeKeyAndOrderFront(nil)
        try #require(active.firstResponder === second.terminal)
        try app.press("1", keyCode: UInt16(kVK_ANSI_1), in: active)
        try await eventually(group.selectedWindow === window)
        try app.type(
            "1", keyCode: UInt16(kVK_ANSI_1), in: first.terminal, modifiers: .command,
            eventType: .keyUp)
        for terminal in terminals { terminal.send(txt: "probe\n") }
        try await eventually(terminals.allSatisfy { $0.transcript.contains("shortcut-bytes:") })
        #expect(
            terminals.allSatisfy { $0.transcript.contains("shortcut-bytes:70726f6265:done") })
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
