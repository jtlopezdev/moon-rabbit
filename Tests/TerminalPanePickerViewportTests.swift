// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func panePickerPreservesTheBrowsedRowsDuringAQuestionUpdate() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let (picker, initialChoices) = try await openWaitingPanePicker(in: app)
        defer { picker.dismiss() }
        var choices = initialChoices
        picker.table.scrollRowToVisible(12)
        let browsedRows = picker.table.visibleRect
        try #require(!browsedRows.intersects(picker.table.rect(ofRow: 0)))

        let question = "Which branch?"
        choices[12] = waitingPaneChoice(id: choices[12].id, index: 12, question: question)
        picker.picker.refresh(choices)
        #expect(picker.table.visibleRect == browsedRows)
        #expect(picker.table.selectedRow == 0)
        let row = try #require(picker.table.view(atColumn: 0, row: 12, makeIfNecessary: true))
        #expect(textValues(in: row).contains(question))

        try picker.key("\u{f701}", code: kVK_DownArrow, in: app)
        #expect(picker.table.selectedRow == 1)
        #expect(picker.table.visibleRect.intersects(picker.table.rect(ofRow: 1)))
    }

    @Test
    func panePickerKeepsAnInitiallyVisibleSelectionInViewWhenItMoves() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let (picker, initialChoices) = try await openWaitingPanePicker(in: app)
        defer { picker.dismiss() }
        var choices = initialChoices
        try #require(picker.table.visibleRect.intersects(picker.table.rect(ofRow: 0)))

        choices[0] = TerminalPaneChoice(
            id: choices[0].id, title: choices[0].title, folder: nil, position: nil,
            status: nil, canReveal: true, question: nil)
        picker.picker.refresh(choices)
        #expect(picker.table.selectedRow == choices.count - 1)
        #expect(picker.table.visibleRect.intersects(picker.table.rect(ofRow: choices.count - 1)))
    }

    @Test(arguments: [false, true])
    func panePickerKeepsTheBrowsedPaneAnchoredDuringChangesAboveIt(reorder: Bool) async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let (picker, initialChoices) = try await openWaitingPanePicker(in: app)
        defer { picker.dismiss() }
        let table = picker.table
        let anchorRow = 12
        let inset: CGFloat = 8
        table.scroll(NSPoint(x: 0, y: table.rect(ofRow: anchorRow).minY + inset))
        try #require(table.rows(in: table.visibleRect).location == anchorRow)
        try #require(!table.visibleRect.intersects(table.rect(ofRow: 0)))

        picker.picker.refresh(choicesChangingAboveTheAnchor(initialChoices, reorder: reorder))
        let expectedRow = reorder ? anchorRow - 8 : anchorRow
        try expectBrowsedPane(in: table, row: expectedRow, inset: inset)
        #expect(table.selectedRow == (reorder ? initialChoices.count - 8 : 0))
    }

    @Test(arguments: [false, true])
    func panePickerKeepsTheBrowsedPaneAnchoredAfterReadingDuringARefresh(reorder: Bool) async throws
    {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let (picker, choices) = try await openWaitingPanePicker(in: app)
        defer { picker.dismiss() }
        let table = picker.table
        let anchorRow = 12
        let inset: CGFloat = 8
        table.selectRowIndexes(IndexSet(integer: anchorRow), byExtendingSelection: false)
        table.scroll(NSPoint(x: 0, y: table.rect(ofRow: anchorRow).minY + inset))
        try #require(table.rows(in: table.visibleRect).location == anchorRow)
        let reader = try picker.readQuestion()

        picker.picker.refresh(choicesChangingAboveTheAnchor(choices, reorder: reorder))
        try app.type("\u{1b}", keyCode: UInt16(kVK_Escape), in: reader)
        let expectedRow = reorder ? anchorRow - 8 : anchorRow
        try expectBrowsedPane(in: table, row: expectedRow, inset: inset)
        #expect(table.selectedRow == expectedRow)
    }

    private func expectBrowsedPane(in table: NSTableView, row: Int, inset: CGFloat) throws {
        #expect(table.rows(in: table.visibleRect).location == row)
        #expect(abs(table.visibleRect.minY - table.rect(ofRow: row).minY - inset) < 1)
        let view = try #require(table.view(atColumn: 0, row: row, makeIfNecessary: true))
        #expect(textValues(in: view).contains("Pane 12"))
    }

    @Test
    func panePickerRevealsTheBrowsedPanesTitleWhenItsQuestionDisappears() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        defer { app.close() }
        let (picker, initialChoices) = try await openWaitingPanePicker(in: app)
        defer { picker.dismiss() }
        let table = picker.table
        let row = 12
        let inset: CGFloat = 56
        table.scroll(NSPoint(x: 0, y: table.rect(ofRow: row).minY + inset))
        try #require(table.rows(in: table.visibleRect).location == row)

        var choices = initialChoices
        choices[row] = waitingPaneChoice(id: choices[row].id, index: row, question: nil)
        picker.picker.refresh(choices)
        #expect(table.rows(in: table.visibleRect).location == row)
        #expect(abs(table.visibleRect.minY - table.rect(ofRow: row).minY) < 1)
    }

    private func choicesChangingAboveTheAnchor(_ choices: [TerminalPaneChoice], reorder: Bool)
        -> [TerminalPaneChoice]
    {
        choices.enumerated().map { index, pane in
            guard index < 8 else { return pane }
            return TerminalPaneChoice(
                id: pane.id, title: pane.title, folder: pane.folder, position: pane.position,
                status: reorder ? .resultReady : .needsInput, canReveal: pane.canReveal,
                question: nil)
        }
    }

    private func openWaitingPanePicker(in app: AppFixture) async throws
        -> (PanePickerControls, [TerminalPaneChoice])
    {
        let origin = try #require(app.delegate.controllers.first?.window)
        let picker = try await PanePickerControls.open(in: app, from: origin)
        let choices = (0..<20).map {
            waitingPaneChoice(id: UUID(), index: $0, question: "Ready to deploy?")
        }
        picker.picker.refresh(choices)
        try picker.key("\u{f701}", code: kVK_DownArrow, in: app)
        try #require(picker.table.selectedRow == 0)
        return (picker, choices)
    }

    private func waitingPaneChoice(id: UUID, index: Int, question: String?) -> TerminalPaneChoice {
        TerminalPaneChoice(
            id: id, title: "Pane \(index)", folder: nil, position: nil,
            status: .needsInput, canReveal: true, question: question)
    }
}
