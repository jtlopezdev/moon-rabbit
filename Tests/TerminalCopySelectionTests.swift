// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import AppKitTesting
    import SwiftTerm
    import Testing

    @testable import MoonRabbit

    extension TerminalWindowTests {
        @Test(arguments: [2, 80], [false, true])
        func ordinaryCopyDistinguishesTheWrapGapFromASpace(columns: Int, literal: Bool) throws {
            let fixture = try CopySelectionFixture()
            defer { fixture.close() }
            let view = fixture.view
            view.resize(cols: columns, rows: 2)
            let prefix = String(repeating: "x", count: columns - 2)
            view.feed(text: prefix + (literal ? "C A" : "C界\rA"))
            try #require(fixture.find.setString(" ", forType: .string))
            let previous = NSMenuItem()
            previous.tag = Int(NSFindPanelAction.previous.rawValue)
            view.performFindPanelAction(previous)
            try #require(view.selectionActive && view.getSelection() == (literal ? " " : ""))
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
        func ordinaryCopyRejectsASelectionLostAfterValidation() throws {
            let fixture = try CopySelectionFixture()
            defer { fixture.close() }
            let view = fixture.view
            view.feed(text: "alpha beta")
            view.setSelectionRange(start: Position(col: 0, row: 0), end: Position(col: 5, row: 0))
            try #require(view.validateUserInterfaceItem(fixture.copy))
            let change = fixture.board.changeCount
            view.selectNone()
            try #require(view.getSelection() == nil)
            view.copy(fixture.copy)
            #expect(fixture.board.changeCount == change)
            #expect(fixture.board.data(forType: .string) == Data("sentinel".utf8))
            #expect(fixture.activity.count(.noSelection) == 1)
            #expect(!view.validateUserInterfaceItem(fixture.copy))
        }

        @Test
        func copyCannotBorrowAnotherDocumentAfterClose() throws {
            let fixture = try CopySelectionFixture()
            defer { fixture.close() }
            let other = try CopySelectionFixture()
            defer { other.close() }
            let view = fixture.view
            view.feed(text: "closed")
            view.setSelectionRange(start: Position(col: 0, row: 0), end: Position(col: 6, row: 0))
            try #require(view.validateUserInterfaceItem(fixture.copy))
            let first = fixture.board.changeCount
            let second = other.board.changeCount
            fixture.session.close()
            try #require(view.getSelection() == "closed")
            view.copy(fixture.copy)
            view.processDelegate = other.session
            view.copy(fixture.copy)
            #expect(fixture.board.changeCount == first && other.board.changeCount == second)
            #expect(fixture.board.data(forType: .string) == Data("sentinel".utf8))
            #expect(fixture.activity.count(.noSelection) == 2)
            #expect(fixture.activity.count(.writeAccepted) == 0)
            #expect(other.activity.count(.writeAccepted) == 0)
        }

        @Test
        func copyRechecksTheBlockEvenWhenCountingIsPaused() throws {
            let fixture = try CopySelectionFixture()
            defer { fixture.close() }
            let view = fixture.view
            view.feed(text: "alpha beta")
            view.setSelectionRange(start: Position(col: 0, row: 0), end: Position(col: 5, row: 0))
            try #require(view.validateUserInterfaceItem(fixture.copy))
            let change = fixture.board.changeCount
            fixture.activity.isPaused = true
            let window = try #require(view.window)
            func center(_ index: Int) throws -> NSPoint {
                let frame = view.accessibilityFrame(for: NSRange(location: index, length: 1))
                try #require(!frame.isEmpty)
                let point = NSPoint(x: frame.midX, y: frame.midY)
                return view.convert(window.convertPoint(fromScreen: point), from: nil)
            }
            try view.dragSelection(from: center(5), to: center(6), modifiers: .option)
            try #require(view.selectionActive && view.getSelection() == "")
            view.copy(fixture.copy)
            #expect(fixture.board.changeCount == change)
            #expect(fixture.board.data(forType: .string) == Data("sentinel".utf8))
            #expect(fixture.activity.count(.emptySelection) == 0)
        }

        @Test
        func copyWritesTheCurrentSpellingOncePerDispatch() throws {
            let fixture = try CopySelectionFixture()
            defer { fixture.close() }
            let view = fixture.view
            view.feed(text: "old")
            view.setSelectionRange(start: Position(col: 0, row: 0), end: Position(col: 3, row: 0))
            try #require(view.getSelection() == "old")
            try #require(view.validateUserInterfaceItem(fixture.copy))
            let expected = "e\u{301}界"
            view.feed(text: "\r" + expected)
            view.setSelectionRange(start: Position(col: 0, row: 0), end: Position(col: 3, row: 0))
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
            let fixture = try CopySelectionFixture()
            defer { fixture.close() }
            let view = fixture.view
            view.resize(cols: 80, rows: 24)
            let line = String(repeating: "x", count: 70)
            let lines = ["first"] + Array(repeating: line, count: 1_000) + ["last"]
            view.feed(text: lines.joined(separator: "\r\n"))
            view.setSelectionRange(
                start: Position(col: 0, row: 0), end: Position(col: 4, row: lines.count - 1))
            let previous = fixture.board.changeCount
            view.copy(fixture.copy)
            let exact =
                fixture.board.data(forType: .string) == Data(lines.joined(separator: "\n").utf8)
            #expect(exact && fixture.board.changeCount == previous + 1)
            #expect(fixture.activity.count(.writeAccepted) == 1)
        }
    }

    @MainActor
    private struct CopySelectionFixture {
        let suite = UUID().uuidString
        let activity: TerminalCopyActivity
        let board = NSPasteboard.withUniqueName()
        let find = NSPasteboard.withUniqueName()
        let copy = NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        let session: SwiftTermSession
        let view: SystemAppearanceTerminalView
        let host: AppKitHost

        init() throws {
            activity = TerminalCopyActivity(defaults: AppFixture.isolatedDefaults(suiteName: suite))
            session = SwiftTermSession(
                frame: TerminalWindow.defaultContentRect, clipboardPasteboard: board)
            view = session.terminal
            host = try AppKitHost(view, size: TerminalWindow.defaultContentRect.size)
            view.copyActivity = activity
            view.findPasteboard = find
            try #require(view.selectionPasteboard === board && board.name != .general)
            try #require(board.setString("sentinel", forType: .string))
        }

        func close() {
            host.close()
            session.close()
            board.releaseGlobally()
            find.releaseGlobally()
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
    }
#endif
