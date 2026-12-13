// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [SplitDirection.right, .below])
    func splitFindStaysOperableAcrossPortraitAndLandscape(direction: SplitDirection) async throws {
        let app = AppFixture(shellFixture(orientationPrompt))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let first = controller.terminal
        try app.splitPane(direction, in: controller)
        let second = controller.terminal
        try await waitFor("both prompts before resizing") {
            [first, second].allSatisfy { $0.visibleRowsText(0..<1) == ["go go"] }
        }
        let field = try enterFindQuery("go", in: second, app: app)
        let editor = try #require(field.currentEditor() as? NSTextView)
        let portrait = NSSize(width: 320, height: 512)
        let landscape = NSSize(width: portrait.height, height: portrait.width)
        for size in [portrait, landscape, NSSize(width: 512, height: 256), portrait] {
            try fitTerminal(second, to: size)
            try expectSearchAfterResize(in: second, field: field, editor: editor, app: app)
            #expect(controller.terminal === second)
            #expect(first.accessibilitySelectedText() == nil)
        }
        try app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: editor)
        try await expectIndependentReplies(active: second, inactive: first, app: app)
    }

    private var orientationPrompt: String {
        #"""
        /bin/stty -echo || exit 1
        printf 'go go\n'
        while IFS= read -r input; do
            printf 'got <%s>\n' "$input"
        done
        """#
    }

    private func fitTerminal(_ terminal: NSView, to size: NSSize) throws {
        let window = try #require(terminal.window)
        let screen = NSRect(origin: window.frame.origin, size: size)
        let oversized = screen.insetBy(dx: -100, dy: -100)
        let fitted = try #require(
            TerminalWorkspaceFrame.fit(oversized, in: [screen], minimumSize: window.minSize))
        #expect(fitted == screen)
        window.setFrame(fitted, display: true)
        window.contentView?.layoutSubtreeIfNeeded()
        #expect(window.frame.size == size)
        #expect(window.contentLayoutRect.contains(terminal.convert(terminal.bounds, to: nil)))
    }

    private func expectSearchAfterResize(
        in terminal: LocalProcessTerminalView, field: NSSearchField, editor: NSTextView,
        app: AppFixture
    ) throws {
        let window = try #require(terminal.window)
        let bar = try activeFindBar(in: terminal)
        try expectFindFits(bar: bar, field: field, in: terminal)
        #expect(field.currentEditor() === editor && window.firstResponder === editor)
        #expect(field.stringValue == "go")
        let before = terminal.searchMatchSummary("go")
        try #require(before.total == 2)
        for step in 0..<2 {
            let next = (before.index + step) % 2 + 1
            try app.type("\r", keyCode: UInt16(kVK_Return), in: editor)
            #expect(terminal.searchMatchSummary("go").index == next)
            #expect(terminal.accessibilitySelectedText() == "go")
            #expect(
                terminal.accessibilitySelectedTextRange()
                    == NSRange(location: next == 1 ? 0 : 3, length: 2))
            #expect(window.firstResponder === editor)
        }
    }

    private func expectIndependentReplies(
        active: LocalProcessTerminalView, inactive: LocalProcessTerminalView,
        app: AppFixture
    ) async throws {
        let window = try #require(active.window)
        try await expectReply("x", key: kVK_ANSI_X, in: active, app: app)
        #expect(inactive.visibleRowsText(0..<2) == ["go go", ""])
        try app.pressFocusPaneShortcut(in: window)
        try await expectReply("y", key: kVK_ANSI_Y, in: inactive, app: app)
        #expect(active.visibleRowsText(0..<2) == ["go go", "got <x>"])
        try app.pressFocusPaneShortcut(in: window)
        try await expectReply("z", key: kVK_ANSI_Z, in: active, row: 2, app: app)
        // Flush partial lines in both children without another focus change.
        active.send(txt: "a\r")
        inactive.send(txt: "b\r")
        try await waitFor("both input markers") {
            active.visibleRowsText(3..<4).first?.hasSuffix(">") == true
                && inactive.visibleRowsText(2..<3).first?.hasSuffix(">") == true
        }
        #expect(active.visibleRowsText(0..<4) == ["go go", "got <x>", "got <z>", "got <a>"])
        #expect(inactive.visibleRowsText(0..<3) == ["go go", "got <y>", "got <b>"])
    }

    private func expectReply(
        _ text: String, key: Int, in terminal: LocalProcessTerminalView,
        row: Int = 1, app: AppFixture
    ) async throws {
        let window = try #require(terminal.window)
        #expect(window.firstResponder === terminal)
        #expect(window.accessibilityFocusedUIElement as? NSView === terminal)
        try app.type(text, keyCode: UInt16(key), in: terminal)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: terminal)
        let reply = row..<(row + 1)
        try await waitFor("the reply to \(text)") {
            terminal.visibleRowsText(reply).first?.hasSuffix(">") == true
        }
        #expect(terminal.visibleRowsText(reply) == ["got <\(text)>"])
    }
}
