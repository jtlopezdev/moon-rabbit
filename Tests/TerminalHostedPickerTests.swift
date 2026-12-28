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
        try search.typePrintableASCII(query)
        #expect(try search.isFocused)
        #expect(try host.searchField("Search panes").atLookup.value == query)
        try checkSelection(table, count: accept ? 1 : 0)
        if !accept {
            #expect(try host.staticText("No matching panes").atLookup.value == "No matching panes")
        }
    }

    private func checkSelection(_ table: Element, count: Int, selectedRow: Int = 0) throws {
        let snapshot = try table.tableSnapshot
        let selection = count == 0 ? IndexSet() : IndexSet(integer: selectedRow)
        #expect(snapshot.nativeRowCount == count)
        #expect(snapshot.axRowCount == count)
        #expect(snapshot.nativeSelectedRowIndexes == selection)
        #expect(snapshot.axSelectedRowIndexes == selection)
    }

    @Test
    func pickerRefreshKeepsTheVisibleCellAndUpdatesItsAccessibleTitle() throws {
        let id = UUID()
        let picker = TerminalPanePicker { _ in false }
        let panel = try #require(picker.window)
        defer { panel.close() }
        let host = try AppKitHost(window: panel)
        defer { host.close() }
        try #require(picker.prepare([choice(id, "Deploy")], from: nil))
        let content = try #require(panel.contentView)
        let native = try #require(firstSubview(NSTableView.self, in: content))
        let table = try host.byRole(.table, name: "Terminal panes").exactlyOne()
        try checkSelection(table, count: 1)
        let cell = try #require(native.view(atColumn: 0, row: 0, makeIfNecessary: true))
        for title in ["Building", "Testing", "Ready"] {
            picker.refresh([choice(id, title)])
            let row = try #require(try table.tableSnapshot.visibleRows.first)
            #expect(row.staticTexts == [title, "Left pane", "~/work"])
            #expect(native.view(atColumn: 0, row: 0, makeIfNecessary: true) === cell)
            try checkSelection(table, count: 1)
        }
    }

    @Test
    func aTitleThatStopsMatchingLosesSelectionEvenIfItImmediatelyReturns() throws {
        let id = UUID()
        var revealed: [UUID] = []
        let picker = TerminalPanePicker {
            revealed.append($0)
            return true
        }
        let panel = try #require(picker.window)
        defer { panel.close() }
        let host = try AppKitHost(window: panel)
        defer { host.close() }
        try #require(picker.prepare([choice(id, "Deploy")], from: nil))
        let table = try host.byRole(.table, name: "Terminal panes").exactlyOne()
        let search = try host.searchField("Search panes")
        try search.focus()
        try search.typePrintableASCII("deploy")
        try checkSelection(table, count: 1)
        picker.refresh([choice(id, "Testing")])
        try checkSelection(table, count: 0)
        picker.refresh([choice(id, "Deploy")])
        let snapshot = try table.tableSnapshot
        #expect(snapshot.nativeRowCount == 1 && snapshot.axRowCount == 1)
        #expect(snapshot.nativeSelectedRowIndexes.isEmpty && snapshot.axSelectedRowIndexes.isEmpty)
        try host.pressKey(.return)
        #expect(picker.isOpen && revealed.isEmpty)
    }

    @Test
    func pickerPresentsTheLatestTitleWhenAnOffscreenRowScrollsIntoView() throws {
        let picker = TerminalPanePicker { _ in false }
        let panel = try #require(picker.window)
        defer { panel.close() }
        let host = try AppKitHost(window: panel)
        defer { host.close() }
        let id = UUID()
        let other = (0..<30).map { choice(UUID(), "Task \($0)") }
        try #require(picker.prepare(other + [choice(id, "Queued")], from: nil))
        let table = try host.byRole(.table, name: "Terminal panes").exactlyOne()
        let content = try #require(panel.contentView)
        let native = try #require(firstSubview(NSTableView.self, in: content))
        try checkSelection(table, count: other.count + 1)
        try #require(native.view(atColumn: 0, row: other.count, makeIfNecessary: false) == nil)
        picker.refresh(other + [choice(id, "Finished")])
        #expect(native.view(atColumn: 0, row: other.count, makeIfNecessary: false) == nil)
        native.scrollRowToVisible(other.count)
        let row = try #require(try table.tableSnapshot.visibleRows.last)
        #expect(row.staticTexts == ["Finished", "Left pane", "~/work"])
        try checkSelection(table, count: other.count + 1)
    }

    @Test
    func returnRevealsTheOriginalPaneAfterIdenticalRowsSwap() throws {
        let first = choice(UUID(), "Deploy")
        let other = choice(UUID(), "Deploy")
        var revealed: [UUID] = []
        let picker = TerminalPanePicker {
            revealed.append($0)
            return true
        }
        let panel = try #require(picker.window)
        defer { panel.close() }
        let host = try AppKitHost(window: panel)
        defer { host.close() }
        try #require(picker.prepare([first, other], from: nil))
        let table = try host.byRole(.table, name: "Terminal panes").exactlyOne()
        let search = try host.searchField("Search panes")
        try search.focus()
        try search.typePrintableASCII("Deploy")
        try checkSelection(table, count: 2)
        picker.refresh([other, first])
        try checkSelection(table, count: 2, selectedRow: 1)
        try #require(try search.isFocused && revealed.isEmpty)
        try host.pressKey(.return)
        #expect(revealed == [first.id])
        #expect(!picker.isOpen)
        try checkSelection(table, count: 0)
    }

    @Test
    func replacingAPaneWithAnIdenticalLabelDoesNotTransferSelection() throws {
        var revealed: [UUID] = []
        let picker = TerminalPanePicker {
            revealed.append($0)
            return true
        }
        let panel = try #require(picker.window)
        defer { panel.close() }
        let host = try AppKitHost(window: panel)
        defer { host.close() }
        try #require(picker.prepare([choice(UUID(), "Deploy")], from: nil))
        let table = try host.byRole(.table, name: "Terminal panes").exactlyOne()
        try host.searchField("Search panes").focus()
        try checkSelection(table, count: 1)
        picker.refresh([choice(UUID(), "Deploy")])
        let snapshot = try table.tableSnapshot
        #expect(snapshot.nativeSelectedRowIndexes.isEmpty && snapshot.axSelectedRowIndexes.isEmpty)
        try host.pressKey(.return)
        #expect(picker.isOpen && revealed.isEmpty)
    }

    private func choice(_ id: UUID, _ title: String) -> TerminalPaneChoice {
        TerminalPaneChoice(
            id: id, title: title, folder: "~/work", position: "Left pane", status: nil,
            canReveal: true)
    }
}
