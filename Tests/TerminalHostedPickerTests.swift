// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

extension TerminalHostedAccessibilityTests {
    @Test(arguments: [true, false])
    func hostedPickerFiltersAndDismisses(accept: Bool) throws {
        let left = TerminalPaneChoice(
            id: UUID(), title: "Agent review", folder: "~/worktrees/review/moon-rabbit",
            position: "Left pane", status: .needsInput, canReveal: true)
        let right = TerminalPaneChoice(
            id: UUID(), title: "Agent review", folder: "~/worktrees/changes/moon-rabbit",
            position: "Right pane", status: .resultReady, canReveal: true)
        var revealed: [UUID] = []
        let picker = TerminalPanePicker(
            announce: { _, _ in },
            reveal: {
                revealed.append($0)
                return true
            })
        let panel = try #require(picker.window)
        defer { panel.close() }
        let host = try AppKitHost(window: panel)
        defer { host.close() }
        try #require(picker.prepare([right, left], from: nil))
        let table = try host.byRole(.table, name: "Terminal panes").exactlyOne()
        try filterPicker(in: host, table: table, accept: accept)
        #expect(revealed.isEmpty)
        try host.pressKey(accept ? .return : .escape)
        #expect(revealed == (accept ? [left.id] : []))
        #expect(!picker.isOpen)
        try checkSelection(table, count: 0)
    }

    private func checkPickerRows(_ table: Element) throws {
        try checkSelection(table, count: 2)
        let rows = try table.tableSnapshot.visibleRows
        #expect(rows.map(\.index) == [0, 1])
        #expect(
            rows.map(\.staticTexts) == [
                ["Agent review", "Left pane", "Needs Input", "~/worktrees/review/moon-rabbit"],
                ["Agent review", "Right pane", "Result Ready", "~/worktrees/changes/moon-rabbit"],
            ])
    }

    private func filterPicker(in host: AppKitHost, table: Element, accept: Bool) throws {
        try checkPickerRows(table)
        let search = try host.searchField("Search panes")
        try search.focus()
        let query = accept ? "Left pane" : "no matching pane"
        try host.typePrintableASCII(query)
        #expect(try search.isFocused)
        #expect(try host.searchField("Search panes").atLookup.value == query)
        try checkSelection(table, count: accept ? 1 : 0)
        if !accept {
            #expect(try host.staticText("No matching panes").atLookup.value == "No matching panes")
        }
    }

    private func checkSelection(_ table: Element, count: Int) throws {
        let snapshot = try table.tableSnapshot
        let selection = count == 0 ? IndexSet() : IndexSet(integer: 0)
        #expect(snapshot.nativeRowCount == count)
        #expect(snapshot.axRowCount == count)
        #expect(snapshot.nativeSelectedRowIndexes == selection)
        #expect(snapshot.axSelectedRowIndexes == selection)
    }
}
