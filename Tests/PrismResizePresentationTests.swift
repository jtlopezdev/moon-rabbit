// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    private func preparedResize(_ text: String) throws -> PrismTerminalView {
        let host = try HostedPrism(plan: .waitingForInput)
        let view = host.terminal
        view.session.resize(columns: 8, rows: 2)
        view.feed(text: "\u{1b}[H\u{1b}[2J\u{1b}[3J" + text)
        try #require(view.clipboard.name != .general)
        return view
    }

    @Test
    func prismResizeKeepsInteriorBlanksAtWrapBoundaries() throws {
        let view = try preparedResize("A\u{1b}[5GB")
        try #require(view.string == "A   B\n")
        view.select(0..<5)
        view.session.resize(columns: 3, rows: 2)
        #expect(view.string == "A  \n B")
        #expect(view.selectedRange() == NSRange(0..<6))
        let selected = NSRange(0..<5)
        #expect(view.accessibilitySelectedTextRange() == selected)
        #expect(view.accessibilityString(for: selected) == "A   B")
        #expect(view.accessibilitySelectedText() == "A   B")
        let board = privatePasteboard()
        try #require(view.writeSelection(to: board, types: [.string, .rtf]))
        #expect(board.string(forType: .string) == "A   B")
        view.session.resize(columns: 8, rows: 2)
        #expect(view.selectedRange() == NSRange(0..<5))
    }

    @Test
    func prismResizeCarriesDisjointRangesThroughHiddenRows() throws {
        let view = try preparedResize("ABCDEFGH")
        let selection = prismRanges(0..<2, 4..<6)
        view.selectedRanges = selection
        try #require(view.selectedPlainText == "AB\nEF")
        view.session.resize(columns: 2, rows: 1)
        #expect(view.string == "GH")
        #expect(view.selectionCoordinates.count == 2 && view.selectionCoordinates.hasSelection)
        #expect(view.selectedRange().length == 0 && view.hasSelection)
        #expect(view.accessibilitySelectedTextRanges() == selection)
        #expect(view.accessibilitySelectedText() == "AB\nEF")
        let service = privatePasteboard()
        try #require(view.writeSelection(to: service, types: [.string, .rtf]))
        #expect(service.string(forType: .string) == "AB\nEF")
        view.copy(nil)
        #expect(view.clipboard.string(forType: .string) == "AB\nEF")
        view.session.resize(columns: 8, rows: 2)
        #expect(view.selectedRanges == selection)
        #expect(view.accessibilitySelectedTextRanges() == selection)
    }

    @Test(arguments: [false, true])
    func prismResizeAccountsForUnpaintedOutput(replace: Bool) throws {
        let view = try preparedResize("ABCDEFGH")
        view.select(2..<6)
        let earlier = try #require(view.session.selectionEvidence())
        let pending = replace ? "\rABCDEFGH" : "\r\nnext\r\nlast"
        // Deliver the read to intake but keep its paint pending until after
        // resize. An identical rewrite must not acquire the old selection.
        view.session.dataReceived(slice: Array(pending.utf8)[...])
        try #require(view.string == "ABCDEFGH\n" && view.selectedPlainText == "CDEF")
        view.session.resize(columns: replace ? 9 : 4, rows: 2)
        #expect(view.string == (replace ? "ABCDEFGH\n" : "next\nlast"))
        #expect(view.selectedPlainText == (replace ? nil : "CDEF"))
        #expect(view.accessibilitySelectedText() == (replace ? nil : "CDEF"))
        #expect(view.session.hasTextSelection == !replace)
        #expect(!earlier.isCurrent)
        view.session.render()
        #expect(view.selectedPlainText == (replace ? nil : "CDEF"))
    }

    @Test
    func closingOnClippedSelectionCannotReopenTheSession() throws {
        let view = try preparedResize("\u{1b}[?1049habcdefgh")
        let session = view.session
        view.select(5..<8)
        try #require(view.selectedPlainText == "fgh")
        let center = NotificationCenter.default
        let token = center.addObserver(
            forName: NSTextView.didChangeSelectionNotification, object: view, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                if !session.hasTextSelection && session.terminal.onInput != nil { session.close() }
            }
        }
        defer { center.removeObserver(token) }
        session.resize(columns: 4, rows: 2)
        #expect(session.isClosed)
        #expect(!session.sendText("lost"))
    }
}
