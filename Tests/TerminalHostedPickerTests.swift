// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKitTesting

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
        let panel = try #require(picker.window).scoped()
        let host = try AppKitHost(window: panel).scoped()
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

    private func checkSelection(_ table: Element, count: Int, selectedRow: Int? = 0) throws {
        let snapshot = try table.tableSnapshot
        let selection =
            count == 0 ? IndexSet() : selectedRow.map(IndexSet.init(integer:)) ?? IndexSet()
        #expect(snapshot.nativeRowCount == count)
        #expect(snapshot.axRowCount == count)
        #expect(snapshot.nativeSelectedRowIndexes == selection)
        #expect(snapshot.axSelectedRowIndexes == selection)
    }

    @Test(arguments: [false, true])
    func pickerRefreshPreservesRowContent(offscreen: Bool) throws {
        let picker = TerminalPanePicker { _ in false }
        let panel = try #require(picker.window).scoped()
        let host = try AppKitHost(window: panel).scoped()
        let id = UUID()
        let other = (0..<(offscreen ? 30 : 0)).map { choice(UUID(), "Task \($0)") }
        let initial = choice(id, offscreen ? "Queued" : "Deploy")
        try #require(picker.prepare(other + [initial], from: nil))
        let content = try #require(panel.contentView)
        let native = try #require(firstSubview(NSTableView.self, in: content))
        let table = try host.byRole(.table, name: "Terminal panes").exactlyOne()
        try checkSelection(table, count: other.count + 1)
        let cell = native.view(atColumn: 0, row: other.count, makeIfNecessary: !offscreen)
        try #require((cell == nil) == offscreen)
        for title in offscreen ? ["Finished"] : ["Building", "Testing", "Ready"] {
            picker.refresh(other + [choice(id, title)])
            #expect(
                native.view(atColumn: 0, row: other.count, makeIfNecessary: !offscreen) === cell)
            if offscreen { native.scrollRowToVisible(other.count) }
            let rows = try table.tableSnapshot.visibleRows
            let row = try #require(offscreen ? rows.last : rows.first)
            #expect(row.staticTexts == [title, "Left pane", "~/work"])
            try checkSelection(table, count: other.count + 1)
        }
    }

    enum PaneChange: CaseIterable {
        case removed, replaced, swapped
    }

    @Test(arguments: PaneChange.allCases)
    func pickerSelectionTracksPaneIdentity(change: PaneChange) throws {
        let first = choice(UUID(), "Deploy")
        let other = choice(UUID(), "Deploy")
        var revealed: [UUID] = []
        let picker = TerminalPanePicker {
            revealed.append($0)
            return true
        }
        let panel = try #require(picker.window).scoped()
        let host = try AppKitHost(window: panel).scoped()
        let swap = change == .swapped
        try #require(picker.prepare(swap ? [first, other] : [first], from: nil))
        let table = try host.byRole(.table, name: "Terminal panes").exactlyOne()
        let search = try host.searchField("Search panes")
        try search.focus()
        if change != .replaced { try search.typePrintableASCII(swap ? "Deploy" : "deploy") }
        try checkSelection(table, count: swap ? 2 : 1)
        try refreshPicker(picker, table, change, first, other)
        try #require(try search.isFocused && revealed.isEmpty)
        try host.pressKey(.return)
        #expect(revealed == (swap ? [first.id] : []))
        #expect(picker.isOpen == !swap)
        if swap { try checkSelection(table, count: 0) }
    }

    private func refreshPicker(
        _ picker: TerminalPanePicker, _ table: Element, _ change: PaneChange,
        _ first: TerminalPaneChoice, _ other: TerminalPaneChoice
    ) throws {
        switch change {
        case .swapped:
            picker.refresh([other, first])
        case .replaced:
            picker.refresh([other])
        case .removed:
            picker.refresh([choice(first.id, "Testing")])
            try checkSelection(table, count: 0)
            picker.refresh([first])
        }
        let swap = change == .swapped
        try checkSelection(table, count: swap ? 2 : 1, selectedRow: swap ? 1 : nil)
    }

    private func choice(_ id: UUID, _ title: String) -> TerminalPaneChoice {
        TerminalPaneChoice(
            id: id, title: title, folder: "~/work", position: "Left pane", status: nil,
            canReveal: true)
    }
}
