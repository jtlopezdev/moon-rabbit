// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import AppKitTesting
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit

@MainActor
struct PanePickerControls {
    let picker: TerminalPanePicker
    let panel: NSWindow
    let search: NSSearchField
    let table: NSTableView
    let editor: NSTextView

    var isVisible: Bool { picker.isOpen && panel.isVisible }

    static func open(in app: AppFixture, from origin: NSWindow) async throws -> Self {
        origin.makeKeyAndOrderFront(nil)
        try app.press("P", keyCode: UInt16(kVK_ANSI_P), in: origin, modifiers: [.command, .shift])
        return try await presented(in: app)
    }

    static func presented(in app: AppFixture) async throws -> Self {
        let picker = try #require(app.delegate.panePicker)
        let panel = try #require(picker.window)
        try await waitFor("the pane search field to gain keyboard focus") {
            picker.isOpen && panel.isVisible && panel.firstResponder is NSTextView
        }
        let view = try #require(panel.contentView)
        let search = try #require(firstSubview(NSSearchField.self, in: view))
        let table = try #require(firstSubview(NSTableView.self, in: view))
        let editor = try #require(panel.firstResponder as? NSTextView)
        return Self(picker: picker, panel: panel, search: search, table: table, editor: editor)
    }

    func dismiss() { picker.dismiss() }

    func expectDismissed(focusing responder: NSResponder, in window: NSWindow) throws {
        #expect(window.firstResponder === responder)
        try expectDismissed()
    }

    func expectDismissed() throws {
        #expect(!picker.isOpen)
        // Borrow only after the native action has hidden the panel, before fixture cleanup.
        let host = try AppKitHost(window: panel)
        defer { host.close() }
        let results = try host.byRole(.table, name: "Terminal panes").exactlyOne().tableSnapshot
        #expect(results.nativeRowCount == 0)
        #expect(results.axRowCount == 0)
        #expect(results.nativeSelectedRowIndexes.isEmpty)
        #expect(results.axSelectedRowIndexes.isEmpty)
    }

    func enterQuery(_ query: String) {
        editor.insertText(
            query, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
    }

    func enter(in app: AppFixture) throws { try key("\r", code: kVK_Return, in: app) }

    func key(_ value: String, code: Int, in app: AppFixture) throws {
        try app.type(value, keyCode: UInt16(code), in: editor)
    }

    func selectedText() throws -> [String] {
        try #require(table.selectedRow >= 0)
        let cell = try #require(
            table.view(atColumn: 0, row: table.selectedRow, makeIfNecessary: true))
        return textValues(in: cell)
    }

    func hasVisibleText(_ value: String) -> Bool {
        guard let content = panel.contentView else { return false }
        return visibleText(in: content).contains(value)
    }

    private func visibleText(in view: NSView) -> [String] {
        guard !view.isHidden else { return [] }
        let label = (view as? NSTextField)?.stringValue
        return [label].compactMap { $0 } + view.subviews.flatMap(visibleText)
    }
}
