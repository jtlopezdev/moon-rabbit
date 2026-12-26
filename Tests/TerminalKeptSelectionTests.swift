// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import SwiftTerm
    import Testing

    @testable import MoonRabbit

    extension TerminalWindowTests {
        @Test
        func keepSelectionCanReadThePreviousMatchAfterReturningToLive() async throws {
            let fixture = ReadingFixture()
            defer { fixture.close() }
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

        @Test
        func keepingAnActiveButEmptyGapPreservesTheClipboard() async throws {
            let fixture = ReadingFixture()
            defer { fixture.close() }
            let pane = try await fixture.ready().terminal
            pane.resize(cols: 2, rows: 2)
            pane.feed(text: "\u{1b}[2J\u{1b}[HC界\rA")
            try #require(fixture.app.findPasteboard.setString(" ", forType: .string))
            let previous = NSMenuItem()
            previous.tag = Int(NSFindPanelAction.previous.rawValue)
            pane.performFindPanelAction(previous)
            try #require(pane.selectionActive && pane.getSelection() == "")
            let before = fixture.board.changeCount
            let item = try #require(fixture.edit.item(withTitle: "Keep Selection"))
            fixture.edit.update()
            try #require(item.isEnabled)
            fixture.edit.performActionForItem(at: fixture.edit.index(of: item))
            try await dismissReadingWarning(try #require(pane.window), message: "no selected text")
            #expect(fixture.activity.runtime.events.map(\.outcome) == [.emptySelection])
            #expect(fixture.board.changeCount == before)
            #expect(fixture.app.delegate.readers.windows.isEmpty)
        }

        @Test
        func keepSelectionSamplesAtDispatchAndRejectsAReaderTarget() async throws {
            let fixture = ReadingFixture()
            defer { fixture.close() }
            let session = try await fixture.ready()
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
            let app = AppFixture(unlaunched: delegate, findPasteboard: .withUniqueName())
            defer { app.close() }
            app.finishLaunching()
            let session = try #require(sessions.created.first)
            let window = try #require(session.view.window)
            selectMenuSource(window, in: app)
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
            let fixture = ReadingFixture()
            defer { fixture.close() }
            let session = try await fixture.ready()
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
            let fixture = ReadingFixture()
            defer { fixture.close() }
            let session = try await fixture.ready()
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
            try await waitFor("the program to replace the document and exit") {
                !session.isRunning && pane.accessibilityValue() as? String == "done"
            }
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

        @Test
        func keepingAnExpiredSelectionNeverFallsBackToVisibleText() async throws {
            let fixture = ReadingFixture()
            defer { fixture.close() }
            let pane = try await fixture.ready().terminal
            pane.setSelectionRange(start: Position(col: 0, row: 0), end: Position(col: 7, row: 0))
            let item = try #require(fixture.edit.item(withTitle: "Keep Selection"))
            fixture.edit.update()
            try #require(item.isEnabled)
            let window = try #require(pane.window)
            let before = fixture.board.changeCount
            pane.selectNone()
            fixture.app.delegate.keepSelection(item)
            try await dismissReadingWarning(window, message: "no selected text")
            #expect(fixture.activity.runtime.events.map(\.outcome) == [.noSelection])
            #expect(fixture.app.delegate.readers.windows.isEmpty)
            #expect(fixture.board.changeCount == before)
        }
    }
#endif
