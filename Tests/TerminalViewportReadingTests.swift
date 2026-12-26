// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import SwiftTerm
    import Testing

    @testable import MoonRabbit

    extension TerminalWindowTests {
        @Test
        func cursorPaddingCannotCreateAReading() async throws {
            let fixture = ReadingFixture()
            defer { fixture.close() }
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
            let fixture = ReadingFixture()
            defer { fixture.close() }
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
            let fixture = ReadingFixture()
            defer { fixture.close() }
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
#endif
