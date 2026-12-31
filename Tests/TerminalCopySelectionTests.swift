// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKitTesting

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [2, 80], [false, true])
    func ordinaryCopyDistinguishesTheWrapGapFromASpace(columns: Int, literal: Bool) throws {
        let fixture = try CopySelectionFixture().scoped()
        let view = fixture.view
        view.session.resize(columns: columns, rows: 2)
        let prefix = String(repeating: "x", count: columns - 2)
        view.feed(text: prefix + (literal ? "C A" : "C界\rA"))
        try #require(fixture.find.setString(" ", forType: .string))
        let previous = NSMenuItem()
        previous.tag = Int(NSFindPanelAction.previous.rawValue)
        view.performFindPanelAction(previous)
        try #require(
            view.session.hasTextSelection && view.selectedPlainText == (literal ? " " : ""))
        let richText = Data("<b>sentinel</b>".utf8)
        try #require(fixture.board.setData(richText, forType: .html))
        let change = fixture.board.changeCount
        let findChange = fixture.find.changeCount
        try #require(view.validateUserInterfaceItem(fixture.copy))
        #expect(fixture.activity.count(.emptySelection) == 0)
        view.copy(fixture.copy)
        #expect(fixture.board.changeCount == change + (literal ? 1 : 0))
        #expect(fixture.board.data(forType: .string) == Data((literal ? " " : "sentinel").utf8))
        #expect(fixture.board.data(forType: .html) == (literal ? nil : richText))
        #expect(fixture.find.changeCount == findChange)
        #expect(fixture.activity.count(literal ? .writeAccepted : .emptySelection) == 1)
    }

    @Test
    func copyRechecksMissingAndEmptySelectionsAfterValidation() throws {
        let fixture = try CopySelectionFixture().scoped()
        let view = fixture.view
        view.feed(text: "alpha beta")
        try fixture.validateCopyOfAlpha()
        let change = fixture.board.changeCount
        view.select(0..<0)
        try #require(view.selectedPlainText == nil)
        view.copy(fixture.copy)
        fixture.expectBoardUnchanged(since: change)
        #expect(fixture.activity.count(.noSelection) == 1)
        #expect(!view.validateUserInterfaceItem(fixture.copy))

        try fixture.validateCopyOfAlpha()
        fixture.activity.isPaused = true
        try view.selectWrapGap()
        view.copy(fixture.copy)
        fixture.expectBoardUnchanged(since: change)
        #expect(fixture.activity.count(.emptySelection) == 0)
        #expect(fixture.activity.runtime.events.map(\.outcome) == [.noSelection])
        fixture.activity.isPaused = false
        view.copy(fixture.copy)
        fixture.expectBoardUnchanged(since: change)
        #expect(fixture.activity.count(.emptySelection) == 1)
        #expect(fixture.activity.runtime.events.map(\.outcome) == [.noSelection, .emptySelection])
    }

    @Test
    func copyCannotBorrowAnotherDocumentAfterClose() throws {
        let fixture = try CopySelectionFixture().scoped()
        let other = try CopySelectionFixture().scoped()
        let view = fixture.view
        view.feed(text: "closed")
        view.select(0..<6)
        try #require(view.validateUserInterfaceItem(fixture.copy))
        let first = fixture.board.changeCount
        let second = other.board.changeCount
        fixture.session.close()
        try #require(view.selectedPlainText == "closed")
        view.copy(fixture.copy)
        view.fileSession = other.session
        view.copy(fixture.copy)
        #expect(fixture.board.changeCount == first && other.board.changeCount == second)
        #expect(fixture.board.data(forType: .string) == Data("sentinel".utf8))
        #expect(fixture.activity.count(.noSelection) == 2)
        #expect(fixture.activity.count(.writeAccepted) == 0)
        #expect(other.activity.count(.writeAccepted) == 0)
    }

    @Test
    func copyWritesTheCurrentSpellingOncePerDispatch() throws {
        let fixture = try CopySelectionFixture().scoped()
        let view = fixture.view
        view.feed(text: "old")
        view.select(0..<3)
        try #require(view.selectedPlainText == "old")
        try #require(view.validateUserInterfaceItem(fixture.copy))
        let expected = "e\u{301}界"
        view.feed(text: "\r" + expected)
        view.select(0..<3)
        for index in 1...3 {
            if index == 3 { fixture.activity.isPaused = true }
            let before = fixture.board.changeCount
            view.copy(fixture.copy)
            #expect(fixture.board.data(forType: .string) == Data(expected.utf8))
            #expect(fixture.board.changeCount == before + 1)
            #expect(fixture.activity.count(.writeAccepted) == min(index, 2))
        }
    }

    @Test
    func copyIncludesTheFullSelectionOutsideTheViewport() throws {
        let fixture = try CopySelectionFixture().scoped()
        let view = fixture.view
        view.session.resize(columns: 80, rows: 24)
        let line = String(repeating: "x", count: 70)
        let lines = ["first"] + Array(repeating: line, count: 1_000) + ["last"]
        view.feed(text: lines.joined(separator: "\r\n"))
        try #require(view.session.machine.historyCount == lines.count - 24)
        view.selectAll(nil)
        let previous = fixture.board.changeCount
        view.copy(fixture.copy)
        #expect(fixture.board.data(forType: .string) == Data(lines.joined(separator: "\n").utf8))
        #expect(fixture.board.changeCount == previous + 1)
        #expect(fixture.activity.count(.writeAccepted) == 1)
    }

    @Test
    func copyIncludesRowsClippedByTheNativeView() throws {
        let fixture = try CopySelectionFixture().scoped()
        let view = fixture.view
        // TextKit can expose fewer rows than the retained terminal viewport.
        // Select the entire presented document, including the clipped bottom.
        let rows = 500
        view.session.resize(columns: 80, rows: rows)
        let line = String(repeating: "x", count: 70)
        let lines = ["first"] + Array(repeating: line, count: rows - 2) + ["last"]
        view.feed(text: lines.joined(separator: "\r\n"))
        try #require(view.rows < rows && view.session.machine.rows == rows)
        view.selectAll(nil)
        let previous = fixture.board.changeCount
        view.copy(fixture.copy)
        let exact =
            fixture.board.data(forType: .string) == Data(lines.joined(separator: "\n").utf8)
        #expect(exact && fixture.board.changeCount == previous + 1)
        #expect(fixture.activity.count(.writeAccepted) == 1)
    }
}

@MainActor
private struct CopySelectionFixture: TestFixture {
    let suite = UUID().uuidString
    let activity: TerminalCopyActivity
    let board = NSPasteboard.withUniqueName()
    let find = NSPasteboard.withUniqueName()
    let copy = NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    let session: PrismSession
    let view: PrismTerminalView
    let host: AppKitHost

    init() throws {
        activity = TerminalCopyActivity(
            defaults: AppFixture.isolatedDefaults(suiteName: suite), pasteboard: board)
        activity.isPaused = false
        session = PrismSession(
            frame: TerminalWindow.defaultContentRect, clipboardPasteboard: board)
        session.launch(.waitingForInput)
        view = session.terminal
        host = try AppKitHost(view, size: TerminalWindow.defaultContentRect.size)
        view.recordCopy(with: activity)
        view.findPasteboard = find
        try #require(view.clipboard === board && board.name != .general)
        try #require(board.setString("sentinel", forType: .string))
    }

    func validateCopyOfAlpha() throws {
        view.select(0..<5)
        try #require(view.selectedPlainText == "alpha")
        try #require(view.validateUserInterfaceItem(copy))
    }

    func expectBoardUnchanged(since change: Int, sourceLocation: SourceLocation = #_sourceLocation)
    {
        #expect(board.changeCount == change, sourceLocation: sourceLocation)
        #expect(
            board.data(forType: .string) == Data("sentinel".utf8), sourceLocation: sourceLocation)
    }

    func close() {
        host.close()
        session.close()
        board.releaseGlobally()
        find.releaseGlobally()
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }
}

extension PrismTerminalView {
    // Select only the layout separator in a soft wrap. It has a physical
    // range, but contributes no text to Find, Copy or Keep Selection.
    func selectWrapGap() throws {
        let width = session.machine.columns
        feed(text: "\u{1b}[2J\u{1b}[H" + String(repeating: "x", count: width) + "y")
        select(width..<(width + 1))
        try #require(session.hasTextSelection && selectedPlainText == "")
    }
}
