// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    private func appMenus() throws -> (NSMenu, NSMenu) {
        // Inventory the app's menus before macOS adds Dictation and other system commands.
        let delegate = TerminalApplicationDelegate(
            launchPlan: shellFixture(""), defaults: AppFixture.isolatedDefaults()
        ) { SwiftTermSession(frame: $0) }
        delegate.installSecureKeyboard { _ in noErr }
        let main = delegate.makeMenu(windowMenu: delegate.makeWindowMenu())
        let view = try #require(main.item(withTitle: "View")?.submenu)
        let fonts = try #require(view.item(withTitle: "Terminal Font")?.submenu)
        try #require(fonts.delegate?.menuNeedsUpdate?(fonts) != nil)
        try #require(!fonts.items.isEmpty)
        let bar = TerminalFindControls()
        let options = try #require(findSearchField(in: bar)?.searchMenuTemplate)
        return (main, options)
    }

    @Test
    func visibleMenuCommandsExposeTheirLabelAndRole() throws {
        let (main, options) = try appMenus()
        let items =
            main.items.compactMap(\.submenu).flatMap { menuItems(in: $0) }
            + menuItems(in: options)
        try #require(items.contains { $0.title == "Split Right" })
        try #require(items.contains { $0.title == "Regular Expression" })
        for item in items where !item.isSeparatorItem && !item.isHidden {
            expectMenuLabel(item, role: .menuItem)
        }
    }

    @Test
    func installedMenuBarExposesItsTitles() throws {
        let app = AppFixture(shellFixture("IFS= read -r command"))
        defer { app.close() }
        let bar = try #require(app.application.mainMenu)
        // AppKit supplies the first heading when the menu is installed.
        let first = try #require(bar.items.first)
        try #require(!first.isHidden)
        let name = try #require(
            Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
        expectMenuLabel(first, role: .menuBarItem, heading: name)
        for item in bar.items.dropFirst() where !item.isHidden {
            expectMenuLabel(item, role: .menuBarItem)
        }
    }

    func expectMenuLabel(
        _ item: NSMenuItem, role: NSAccessibility.Role, heading: String? = nil
    ) {
        let visible = heading ?? item.attributedTitle?.string ?? item.title
        #expect(!visible.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        #expect(item.isAccessibilityElement(), "\(visible)")
        #expect(item.accessibilityRole() == role, "\(visible)")
        #expect(item.accessibilityTitle()?.contains(visible) == true, "\(visible)")
        #expect(item.accessibilityLabel()?.contains(visible) == true, "\(visible)")
    }

    @Test
    func characterShortcutsRequireANonPrintingModifier() throws {
        let (main, options) = try appMenus()
        let commands = menuItems(in: main) + menuItems(in: options)
        try #require(commands.contains { $0.keyEquivalent == "f" })
        try #require(
            commands.contains { $0.allowsKeyEquivalentWhenHidden && $0.keyEquivalent == "=" })
        let printable = CharacterSet.alphanumerics.union(.symbols).union(.punctuationCharacters)
        // Option can compose printable text, including right Option-B (∫) on a US keyboard.
        for item in commands where item.keyEquivalent.rangeOfCharacter(from: printable) != nil {
            let modifiers = item.keyEquivalentModifierMask.intersection([
                .command, .control, .function,
            ])
            #expect(!modifiers.isEmpty, "\(item.title) claims \(item.keyEquivalent)")
        }
    }

    @Test
    func keyboardCanLeaveFindAndPickerWhenTheChildTracksThePointer() async throws {
        let app = AppFixture(shellFixture(mouseTrackingPrompt))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let left = controller.terminal
        let right = try app.splitRight(in: controller)
        try await requireMouseTracking(in: [left, right])
        try app.type("f", keyCode: UInt16(kVK_ANSI_F), in: right)
        try app.type("f", keyCode: UInt16(kVK_ANSI_F), in: right)
        try await dismissSearches(in: window, app: app, terminal: right)
        try app.type("O", keyCode: UInt16(kVK_ANSI_O), in: right, modifiers: [.command, .shift])
        #expect(window.accessibilityFocusedUIElement as? NSView === left)
        try app.type("P", keyCode: UInt16(kVK_ANSI_P), in: left, modifiers: .shift)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: left)
        try app.type("O", keyCode: UInt16(kVK_ANSI_O), in: left, modifiers: [.command, .shift])
        try app.type("\r", keyCode: UInt16(kVK_Return), in: right)
        try await waitFor("the exact input received by each child") {
            left.visibleRowsText(0..<1) == ["received <P>"]
                && right.visibleRowsText(0..<1) == ["received <ffxy>"]
        }
    }

    private func requireMouseTracking(in panes: [LocalProcessTerminalView]) async throws {
        try await waitFor("both children to enable mouse tracking") {
            panes.allSatisfy { $0.currentMouseMode == .buttonEventTracking }
        }
        try #require(panes.allSatisfy { $0.allowMouseReporting })
    }

    private var mouseTrackingPrompt: String {
        #"""
        /bin/stty -echo || exit 1
        printf '\033[?1002h\033[?1006h'
        IFS= read -r line
        printf '\033[?1002l\033[?1006l'
        case "$line" in
            P|ffxy) printf 'received <%s>' "$line" ;;
            *) printf 'unexpected input' ;;
        esac
        IFS= read -r line
        """#
    }

    private func dismissSearches(
        in window: NSWindow, app: AppFixture, terminal: LocalProcessTerminalView
    ) async throws {
        try app.type("f", keyCode: UInt16(kVK_ANSI_F), in: terminal, modifiers: .command)
        let editor = try #require(window.firstResponder as? NSTextView)
        let bar = try activeFindBar(in: terminal)
        #expect(findSearchField(in: bar)?.currentEditor() === editor)
        try app.type("\u{1B}", keyCode: UInt16(kVK_Escape), in: editor)
        #expect(bar.isHidden)
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
        try app.type("x", keyCode: UInt16(kVK_ANSI_X), in: terminal)
        try app.type("P", keyCode: UInt16(kVK_ANSI_P), in: terminal, modifiers: [.command, .shift])
        let controls = try await PanePickerControls.presented(in: app)
        try controls.key("\u{1B}", code: kVK_Escape, in: app)
        #expect(!controls.panel.isVisible)
        #expect(!controls.picker.isOpen)
        #expect(window.firstResponder === terminal)
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
        try app.type("y", keyCode: UInt16(kVK_ANSI_Y), in: terminal)
    }
}
