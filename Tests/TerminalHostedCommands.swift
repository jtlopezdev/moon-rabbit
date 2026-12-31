// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKitTesting

@testable import MoonRabbit

extension TerminalHostedAccessibilityTests {
    @Test
    func hostedFocusWatchSeesRestorationInsideTheResponderCallback() throws {
        let fixture = try HostedTerminal().scoped()
        let window = fixture.window
        let terminal = fixture.left.terminal
        let notify = window.onFirstResponderChanged
        defer { window.onFirstResponderChanged = notify }
        var restored = false
        window.onFirstResponderChanged = { [weak window] responder in
            notify?(responder)
            guard let window, responder === window else { return }
            restored = window.makeFirstResponder(terminal)
        }
        let (watch, stop) = try fixture.observeFocus(in: fixture.left)
        defer { stop() }
        try watch.verify()
        try #require(window.makeFirstResponder(nil))
        try #require(restored && window.firstResponder === terminal)
        do {
            try watch.verify()
            Issue.record("Restoring focus inside the callback hid a departure")
        } catch let error as AppKitTestError {
            #expect(error.reason == .noFocus)
        }
    }

    // This offer must have its own fixture. A refusal can still have side effects.
    @Test
    func hostedSplitWindowLeavesCommandFForTheMenu() async throws {
        let fixture = try HostedTerminal().scoped()
        try await fixture.waitForOutput("latest line")
        let right = try await fixture.split()
        let field = fixture.host.byRole(.textField, name: "Find in Terminal")
        try #require(try field.all().isEmpty)
        let before = HostedPasteboardState(fixture.find)
        let leftOutput = fixture.left.output
        let rightOutput = right.output
        try right.element.verifyWindowDeclines(command: "f") {
            try field.all().isEmpty && HostedPasteboardState(fixture.find) == before
                && fixture.controller.terminalView === right.terminal
                && fixture.left.output == leftOutput && right.output == rightOutput
        }
        // Echo is off. A stray byte can still be waiting in the child's input buffer.
        try fixture.enter("after decline", in: right)
        try await waitFor("right shell receipt") { right.output.contains("after decline") }
        fixture.expectReplies(["after decline"], in: right)
        fixture.expectReplies([], in: fixture.left)
    }

    enum Navigation: CaseIterable { case returnKey, next, previous }

    @Test(arguments: Navigation.allCases)
    func hostedFindAdvancesBetweenIdenticalMatches(_ navigation: Navigation) async throws {
        // With two hits, Previous and Next land on the same occurrence.
        let fixture = try HostedTerminal(setup: "printf '🐇lthird\\n'").scoped()
        try await fixture.waitForOutput("🐇lthird")
        let field = try fixture.openFind()
        try field.typePrintableASCII("l")
        try expectSelectedL(in: fixture.left, at: 0)
        // Direct key delivery leaves NSApp.currentEvent untouched. The field
        // reads Shift there. Exercise both menu directions independently as well.
        let shifted = NSApp.currentEvent?.modifierFlags.contains(.shift) == true
        let backward = navigation == .previous || (navigation == .returnKey && shifted)
        let third = "latest line\n🐇".utf16.count
        for location in backward ? [third, 7, 0] : [7, third, 0] {
            try #require(try field.isFocused)
            if navigation == .returnKey {
                try fixture.host.pressKey(.return)
            } else {
                let search = try #require(
                    firstSubview(NSSearchField.self, in: fixture.left.terminal))
                let menu = try #require(search.searchMenuTemplate)
                let title = navigation == .next ? "Find Next" : "Find Previous"
                try menu.choose(title)
            }
            try expectSelectedL(in: fixture.left, at: location)
        }
        #expect(try field.isFocused)
        #expect(fixture.find.string(forType: .string) == "l")
    }

    private func expectSelectedL(in pane: HostedPane, at location: Int) throws {
        let selected = try pane.element.textSelection
        let expected = NSRange(location: location, length: 1)
        #expect(pane.terminal.selectedRange() == expected)
        #expect(selected.range == expected)
        #expect(selected.text == "l")
    }
}

extension HostedTerminal {
    // Use production menu items with controlled window selection. No global menu installation.
    func verify(
        _ title: String, in group: String, shortcut: PreparedWindow.Shortcut,
        effect: () throws -> Bool
    ) throws {
        let root = application.makeMenu(windowMenu: application.makeWindowMenu())
        let item = try root.commandItem(title, in: group)
        try prepared.verify(shortcut, in: root, item: item, target: application, effect: effect)
    }

    func observeFocus(in pane: HostedPane, requireActiveWindow: Bool = false) throws
        -> (watch: FocusWatch, stop: () -> Void)
    {
        try #require(try pane.element.isFocused)
        try #require(controller.terminalView === pane.terminal)
        let watch = try pane.element.watchFocus { [weak controller, weak application] in
            if requireActiveWindow && application?.activeController !== controller { return nil }
            return controller?.activePane
        }
        // The controller can restore the original responder before its callback returns.
        // Sample the responder on entry and the resulting pane on exit.
        let notify = window.onFirstResponderChanged
        window.onFirstResponderChanged = { [weak watch] responder in
            watch?.sample()
            notify?(responder)
            watch?.sample()
        }
        return (watch, { [weak window] in window?.onFirstResponderChanged = notify })
    }

    func enter(_ command: String, in pane: HostedPane) throws {
        let (watch, stop) = try observeFocus(in: pane)
        defer { stop() }
        try pane.element.typePrintableASCII(command)
        try watch.verify()
        try host.pressKey(.return)
        try watch.verify()
    }

    func selectAll(in field: Element) throws {
        let root = application.makeMenu(windowMenu: application.makeWindowMenu())
        let item = try #require(
            root.item(withTitle: "Edit")?.submenu?.item(withTitle: "Select All"))
        try withExtendedLifetime(root) { try prepared.verifySelectAll(item, in: field) }
    }

    func switchToLeft() throws {
        try #require(try !left.element.isFocused)
        try verify(
            "Focus Other Pane", in: "Window",
            shortcut: .init("O", keyCode: 31, modifiers: [.command, .shift])
        ) { try left.element.isFocused }
    }

    func closeLeftPane(keeping right: HostedPane) throws {
        try #require(try left.element.isFocused)
        try #require(try host.byRole(.textArea, name: "Terminal").all().count == 2)
        try verify("Close", in: "File", shortcut: .init("w", keyCode: 13)) {
            try right.element.isFocused && host.byRole(.textArea, name: "Terminal").all().count == 1
        }
    }
}
