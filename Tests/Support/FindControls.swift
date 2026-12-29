// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    func enterFindQuery(
        _ query: String, in terminal: LocalProcessTerminalView, app: AppFixture
    ) throws -> NSSearchField {
        let field = try openFindField(in: terminal, app: app)
        try replaceFindQuery(query, in: field)
        return field
    }

    func openFindField(in terminal: LocalProcessTerminalView, app: AppFixture) throws
        -> NSSearchField
    {
        let window = try #require(terminal.window)
        try app.press("f", keyCode: UInt16(kVK_ANSI_F), in: window)
        let editor = try #require(window.firstResponder as? NSTextView)
        let bar = try activeFindBar(in: terminal)
        let field = try #require(findSearchField(in: bar))
        try #require(field.currentEditor() === editor)
        return field
    }

    func openFindField(in terminal: LocalProcessTerminalView, app: HostedCommandWindow) throws
        -> NSSearchField
    {
        try app.openFind()
        let bar = try activeFindBar(in: terminal)
        let field = try #require(findSearchField(in: bar))
        try #require(field.currentEditor() === app.window.firstResponder)
        return field
    }

    func replaceFindQuery(_ query: String, in field: NSSearchField) throws {
        let editor = try #require(field.currentEditor() as? NSTextView)
        editor.insertText(
            query, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        #expect(field.stringValue.utf8.elementsEqual(query.utf8))
    }

    func chooseFindItem(_ title: String, in field: NSSearchField) throws {
        let menu = try #require(field.searchMenuTemplate)
        let item = try #require(menu.item(withTitle: title))
        menu.performActionForItem(at: menu.index(of: item))
    }

    func activeFindBar(in terminal: NSView) throws -> any TerminalFindBar {
        try #require(terminal.subviews.compactMap { $0 as? any TerminalFindBar }.first)
    }

    func findSearchField(in view: NSView) -> NSSearchField? {
        (view as? NSSearchField) ?? view.subviews.lazy.compactMap(findSearchField).first
    }
}
