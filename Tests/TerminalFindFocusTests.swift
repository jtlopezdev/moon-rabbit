// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [
        ("Match Case", "review", "REVIEW"),
        ("Whole Words", "RE", "RE"),
        ("Regular Expression", "q$", "q$"),
    ])
    func changingFindOptionsKeepsTheQueryAndBothShellsIntact(
        _ option: String, query: String, match: String
    ) async throws {
        let app = AppFixture(shellFixture(findOptionPrompt))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let left = controller.terminal
        let right = try app.splitRight(in: controller)
        try await waitFor("the two input prompts") {
            [left, right].allSatisfy { $0.visibleRowsText(0..<1) == ["REVIEW q$"] }
        }
        try app.type("a", keyCode: UInt16(kVK_ANSI_A), in: right)
        let field = try enterFindQuery(query, in: right, app: app)
        let editor = try #require(field.currentEditor() as? NSTextView)
        try expectOptionResult(match, in: right)
        for enabled in [true, false] {
            try chooseFindItem(option, in: field)
            try #require(field.currentEditor() === editor)
            await drainTerminalCallbacks()
            try #require(editor.window?.firstResponder === editor)
            #expect(controller.terminal === right && left.accessibilitySelectedText() == nil)
            try expectOptionResult(enabled ? nil : match, in: right)
            #expect(field.stringValue == query)
        }
        try app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: editor)
        try await checkPendingInput(left: left, right: right, app: app)
    }

    private func expectOptionResult(_ match: String?, in pane: LocalProcessTerminalView) throws {
        let bar = try activeFindBar(in: pane)
        #expect(!bar.isHidden)
        #expect(pane.accessibilitySelectedText() == match)
        let messages = visibleFindFeedback(in: bar).map(\.stringValue)
        #expect(messages == (match == nil ? ["No matches"] : []))
    }

    private var findOptionPrompt: String {
        #"""
        /bin/stty -echo || exit 1
        printf 'REVIEW q$\n'
        IFS= read -r line && printf 'input <%s>\n' "$line"
        IFS= read -r finish
        """#
    }

    private func checkPendingInput(
        left: LocalProcessTerminalView, right: LocalProcessTerminalView, app: AppFixture
    ) async throws {
        let window = try #require(right.window)
        #expect(window.accessibilityFocusedUIElement as? NSView === right)
        try app.type("b", keyCode: UInt16(kVK_ANSI_B), in: right)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: right)
        try await waitFor("the first pending line") {
            right.visibleRowsText(1..<2) == ["input <ab>"]
        }
        #expect(left.visibleRowsText(1..<2) == [""])
        try app.press("O", keyCode: UInt16(kVK_ANSI_O), in: window, modifiers: [.command, .shift])
        #expect(window.accessibilityFocusedUIElement as? NSView === left)
        try app.type("c", keyCode: UInt16(kVK_ANSI_C), in: left)
        try app.type("\r", keyCode: UInt16(kVK_Return), in: left)
        try await waitFor("only the new input in the other pane") {
            left.visibleRowsText(1..<2) == ["input <c>"]
        }
    }
}
