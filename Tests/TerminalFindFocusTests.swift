// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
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
        let app = try HostedCommandWindow(optionInput.shell)
        defer { app.close() }
        let left = app.controller.terminal
        try app.split(.right)
        let right = app.controller.terminal
        try await waitFor("the two input prompts") {
            [left, right].allSatisfy { $0.visibleRowsText(0..<1) == ["REVIEW q$"] }
        }
        try #require(app.window.firstResponder === right)
        try app.prepared.host.typePrintableASCII("a")
        let field = try openFindField(in: right, app: app)
        try replaceFindQuery(query, in: field)
        let editor = try #require(field.currentEditor() as? NSTextView)
        try expectOptionResult(match, in: right)
        for enabled in [true, false] {
            try chooseFindItem(option, in: field)
            try #require(field.currentEditor() === editor)
            await drainTerminalCallbacks()
            try #require(editor.window?.firstResponder === editor)
            #expect(app.controller.terminal === right && left.accessibilitySelectedText() == nil)
            try expectOptionResult(enabled ? nil : match, in: right)
            #expect(field.stringValue == query)
        }
        try app.key(.escape, in: editor)
        try await checkPendingInput(left: left, right: right, app: app)
    }

    private func expectOptionResult(_ match: String?, in pane: LocalProcessTerminalView) throws {
        let bar = try activeFindBar(in: pane)
        #expect(!bar.isHidden)
        #expect(pane.accessibilitySelectedText() == match)
        let messages = visibleFindFeedback(in: bar).map(\.stringValue)
        #expect(messages == (match == nil ? ["No matches"] : []))
    }

    private var optionInput: FindInput { FindInput(prompt: "REVIEW q$") }

    private func checkPendingInput(
        left: LocalProcessTerminalView, right: LocalProcessTerminalView, app: HostedCommandWindow
    ) async throws {
        let window = try #require(right.window)
        #expect(window.accessibilityFocusedUIElement as? NSView === right)
        try #require(app.window.firstResponder === right)
        try app.prepared.host.typePrintableASCII("b")
        try app.key(.return, in: right)
        try await waitFor("the first pending line") {
            right.visibleRowsText(1..<2) == ["got <ab>"]
        }
        #expect(left.visibleRowsText(1..<2) == [""])
        try app.focusOtherPane()
        #expect(window.accessibilityFocusedUIElement as? NSView === left)
        try #require(app.window.firstResponder === left)
        try app.prepared.host.typePrintableASCII("c")
        try app.key(.return, in: left)
        try await optionInput.expectLines(["c"], in: left, marker: "left")
        try await optionInput.expectLines(["ab"], in: right, marker: "right")
    }
}
