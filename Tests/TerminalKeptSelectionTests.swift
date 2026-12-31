// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func keepSelectionCanReadThePreviousMatchAfterReturningToLive() async throws {
        let fixture = ReadingFixture().scoped()
        let pane = try await fixture.ready().terminal
        pane.feed(text: String(repeating: "\r\nnewer", count: 120))
        pane.scroll(toPosition: 0)
        pane.setSelectionRange(start: Position(col: 0, row: 0), end: Position(col: 7, row: 0))
        try #require(pane.getSelection() == "visible")
        try fixture.app.performHistoryItem("Return to Live")
        let excerpt = try fixture.keep("Keep Selection")
        let viewport = try fixture.keep()
        #expect(excerpt.reading.textView.string == "visible")
        #expect(viewport.reading.textView.string.contains("newer"))
        #expect(!viewport.reading.textView.string.contains("visible"))
    }

    enum UnavailableSelection: CaseIterable { case emptyGap, expired }

    @Test(arguments: UnavailableSelection.allCases)
    func unavailableSelectionsPreserveTheClipboard(_ selection: UnavailableSelection) async throws {
        let fixture = ReadingFixture().scoped()
        let pane = try await fixture.ready().terminal
        if selection == .emptyGap {
            try selectEmptyGap(in: pane, fixture: fixture)
        } else {
            pane.setSelectionRange(start: Position(col: 0, row: 0), end: Position(col: 7, row: 0))
        }
        let initial = selection == .emptyGap ? fixture.board.changeCount : nil
        let item = try #require(fixture.edit.item(withTitle: "Keep Selection"))
        fixture.edit.update()
        try #require(item.isEnabled)
        let window = try #require(pane.window)
        let before = initial ?? fixture.board.changeCount
        if selection == .emptyGap {
            fixture.edit.performActionForItem(at: fixture.edit.index(of: item))
        } else {
            pane.selectNone()
            fixture.app.delegate.keepSelection(item)
        }
        try await dismissReadingWarning(window, message: "no selected text")
        #expect(
            fixture.activity.runtime.events.map(\.outcome)
                == (selection == .emptyGap ? [.emptySelection] : [.noSelection]))
        #expect(fixture.board.changeCount == before)
        #expect(fixture.app.delegate.readers.windows.isEmpty)
    }

    private func selectEmptyGap(in pane: SystemAppearanceTerminalView, fixture: ReadingFixture)
        throws
    {
        pane.resize(cols: 2, rows: 2)
        pane.feed(text: "\u{1b}[2J\u{1b}[HC界\rA")
        try #require(fixture.app.findPasteboard.setString(" ", forType: .string))
        let previous = NSMenuItem()
        previous.tag = Int(NSFindPanelAction.previous.rawValue)
        pane.performFindPanelAction(previous)
        try #require(pane.selectionActive && pane.getSelection() == "")
    }

    @Test
    func keepSelectionSamplesAtDispatchAndRejectsAReaderTarget() async throws {
        let (fixture, session) = try await ReadingFixture().start()
        let pane = session.terminal
        let item = try #require(fixture.edit.item(withTitle: "Keep Selection"))
        fixture.edit.update()
        #expect(!item.isEnabled)
        pane.setSelectionRange(start: Position(col: 0, row: 0), end: Position(col: 7, row: 0))
        fixture.edit.update()
        try #require(item.isEnabled)
        pane.setSelectionRange(start: Position(col: 7, row: 0), end: Position(col: 8, row: 0))
        fixture.app.delegate.keepSelection(item)
        let reader = try #require(fixture.app.delegate.readers.windows.first)
        #expect(reader.reading.textView.string.utf8.elementsEqual(" ".utf8))
        #expect(fixture.activity.runtime.events.map(\.action) == [.keepSelection])
        fixture.focus(reader)
        fixture.edit.update()
        #expect(!item.isEnabled)
        fixture.app.delegate.keepSelection(item)
        #expect(fixture.activity.runtime.events.map(\.outcome) == [.retained, .staleTarget])
        #expect(fixture.app.delegate.readers.windows == [reader])
    }

    @Test
    func keepSelectionValidatesWithoutExtractingText() throws {
        let sessions = CompositionSessions()
        let defaults = AppFixture.isolatedDefaults()
        let delegate = TerminalApplicationDelegate(
            launchPlan: shellFixture("exit 0"), defaults: defaults, makeSession: sessions.make)
        delegate.copyActivity = TerminalCopyActivity(defaults: defaults)
        let app = AppFixture(unlaunched: delegate, findPasteboard: .withUniqueName()).scoped()
        app.finishLaunching()
        let session = try #require(sessions.created.first)
        let window = try #require(session.view.window)
        app.selectMenuSource(window)
        let edit = try #require(app.application.mainMenu?.item(withTitle: "Edit")?.submenu)
        let item = try #require(edit.item(withTitle: "Keep Selection"))
        for active in [false, true, true, false] {
            session.hasTextSelection = active
            edit.update()
            #expect(item.isEnabled == active)
        }
        #expect(session.requestedLimits.isEmpty)
        #expect(delegate.copyActivity?.runtime.events.isEmpty == true)
    }

    @Test
    func selectionLimitIsMeasuredInBytesAndNeverTruncates() async throws {
        let (_, session) = try await ReadingFixture().start()
        let pane = session.terminal
        pane.setSelectionRange(start: Position(col: 8, row: 0), end: Position(col: 10, row: 0))
        try #require(pane.getSelection() == "界")
        #expect(session.captureReading(.selection, byteLimit: 3) == .retained("界"))
        #expect(session.captureReading(.selection, byteLimit: 2) == .exceedsLimit)
        pane.selectNone()
        #expect(session.captureReading(.selection, byteLimit: 3) == .unavailable)
    }

    @Test
    func keptSelectionAndViewportRemainDistinctAfterExit() async throws {
        let (fixture, session) = try await ReadingFixture().start()
        let pane = session.terminal
        let before = fixture.board.changeCount
        pane.setSelectionRange(start: Position(col: 7, row: 0), end: Position(col: 10, row: 0))
        try #require(pane.getSelection() == " 界")
        let viewport = try fixture.keep()
        #expect(viewport.reading.textView.string == "visible 界")
        let excerpt = try fixture.keep("Keep Selection")
        #expect(excerpt.title == "Kept Selection")
        #expect(excerpt.reading.textView.string == " 界")
        pane.send(txt: "next\n")
        try await eventually(!session.isRunning && pane.accessibilityValue() as? String == "done")
        pane.window?.close()
        #expect(session.isClosed)
        #expect(viewport.reading.textView.string == "visible 界")
        #expect(excerpt.reading.textView.string == " 界")
        #expect(fixture.board.changeCount == before)
        #expect(fixture.activity.count(.writeAccepted) == 0)
        let log = fixture.activity.runtime.events
        #expect(log.map(\.action) == [.keepVisibleText, .keepSelection])
        #expect(log.map(\.outcome) == [.retained, .retained])
    }
}

extension TerminalWindowTests {
    @Test
    func cursorPaddingCannotCreateAReading() async throws {
        let fixture = ReadingFixture().scoped()
        let session = try await fixture.ready()
        let pane = session.terminal
        pane.feed(text: "\u{1B}[2J\u{1B}[2;4H")
        #expect(pane.accessibilityValue() as? String == "\n   ")
        let before = fixture.board.changeCount
        let item = try #require(fixture.edit.item(withTitle: "Keep Visible Text"))
        fixture.edit.update()
        try #require(item.isEnabled)
        fixture.edit.performActionForItem(at: fixture.edit.index(of: item))
        try #require(fixture.app.delegate.readers.windows.isEmpty)
        try await dismissReadingWarning(try #require(pane.window), message: "no visible text")
        #expect(fixture.activity.runtime.events.map(\.outcome) == [.emptyViewport])
        #expect(fixture.board.changeCount == before)
        pane.feed(text: "\u{1B}[?25l")
        #expect(session.captureReading(.viewport, byteLimit: 0) == .empty)
    }

    @Test
    func keptViewportPreservesPrintedGapsAndMasksConcealedCells() async throws {
        let fixture = ReadingFixture().scoped()
        let session = try await fixture.ready()
        let pane = session.terminal
        pane.feed(text: "\u{1B}[2J\u{1B}[He\u{301}界  \u{1B}[3;3H\u{1B}[8m界x\u{1B}[28mZ ")
        pane.feed(text: "\u{1B}[4;7H")
        let expected = "e\u{301}界  \n\n     Z "
        let limit = expected.utf8.count
        #expect(session.captureReading(.viewport, byteLimit: limit - 1) == .exceedsLimit)
        #expect(session.captureReading(.viewport, byteLimit: limit) == .retained(expected))
        let reader = try fixture.keep()
        #expect(reader.reading.textView.string.utf8.elementsEqual(expected.utf8))
        #expect(fixture.activity.runtime.events.map(\.outcome) == [.retained])
        pane.feed(text: "\u{1B}[?25l")
        #expect(session.captureReading(.viewport, byteLimit: limit) == .retained(expected))
    }

    @Test
    func keptViewportJoinsWrappedRowsInScrolledHistory() async throws {
        let fixture = ReadingFixture().scoped()
        let session = try await fixture.ready()
        let pane = session.terminal
        pane.resize(cols: 8, rows: 3)
        pane.feed(text: "\u{1B}[2J\u{1B}[H\u{1B}[3J12345678AB\r\nnext\r\nlive")
        pane.scroll(toPosition: 0)
        let reader = try fixture.keep()
        #expect(reader.reading.textView.string == "12345678AB\nnext")
        pane.scroll(toPosition: 1)
        #expect(session.captureReading(.viewport, byteLimit: 64) == .retained("AB\nnext\nlive"))
    }
}
