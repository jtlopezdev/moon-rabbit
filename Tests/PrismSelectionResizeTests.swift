// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    private func resizeSelectionPane(_ text: String, columns: Int, rows: Int) throws
        -> PrismTerminalView
    {
        let host = try HostedPrism(plan: .waitingForInput).scoped()
        let view = host.terminal
        try #require(view.clipboard.name != .general && view.findPasteboard.name != .find)
        try #require(view.clipboard.setString("unchanged", forType: .string))
        view.session.resize(columns: columns, rows: rows)
        view.feed(text: "\u{1b}[2J\u{1b}[H\u{1b}[3J" + text)
        return view
    }

    private func expectResizedSelection(
        _ view: PrismTerminalView, _ text: String, at range: Range<Int>,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let span = NSRange(range)
        let board = view.clipboard
        let before = board.changeCount
        #expect(view.accessibilitySelectedTextRange() == span, sourceLocation: sourceLocation)
        #expect(
            view.accessibilitySelectedTextRanges() == prismRanges(range),
            sourceLocation: sourceLocation)
        let selected = try #require(
            view.accessibilitySelectedText(), sourceLocation: sourceLocation)
        #expect(selected.utf8.elementsEqual(text.utf8), sourceLocation: sourceLocation)
        let styled = try #require(
            view.accessibilityAttributedString(for: span), sourceLocation: sourceLocation)
        #expect(styled.string.utf8.elementsEqual(text.utf8), sourceLocation: sourceLocation)
        #expect(board.changeCount == before, sourceLocation: sourceLocation)
        view.copy(nil)
        #expect(board.changeCount == before + 1, sourceLocation: sourceLocation)
        #expect(board.data(forType: .string) == Data(text.utf8), sourceLocation: sourceLocation)
        #expect(view.session.inputRevision == 0, sourceLocation: sourceLocation)
    }

    @Test
    func prismNativeSelectionSurvivesUnicodeReflow() throws {
        let text = "ABCe\u{301}界😀XYZ\r\n1234界5678"
        let view = try resizeSelectionPane(text, columns: 9, rows: 7)
        try #require(view.visibleRowsText(0..<4) == ["ABCe\u{301}界😀X", "YZ", "1234界567", "8"])
        let selected = "e\u{301}界😀XYZ\n1234界56"
        view.select(3..<20)
        try #require(view.historySelection == nil && view.selectedPlainText == selected)
        let before = view.clipboard.changeCount
        // Both wide glyphs now leave a margin gap. Only the hard return belongs to Copy.
        view.session.resize(columns: 5, rows: 7)
        #expect(view.clipboard.changeCount == before)
        #expect(view.visibleRowsText(0..<6) == ["ABCe\u{301}", "界😀X", "YZ", "1234", "界567", "8"])
        #expect(view.selectedRange() == NSRange(3..<22))
        #expect(view.accessibilityRange(for: 4) == NSRange(3..<5))
        #expect(view.accessibilityRange(for: 7) == NSRange(6..<8))
        try expectResizedSelection(view, selected, at: 3..<19)
        view.session.resize(columns: 20, rows: 7)
        #expect(view.visibleRowsText(0..<2) == ["ABCe\u{301}界😀XYZ", "1234界5678"])
        #expect(view.selectedRange() == NSRange(3..<19))
        try expectResizedSelection(view, selected, at: 3..<19)
    }

    @Test
    func prismSelectionSurvivesHeightChangesAcrossHistory() throws {
        let view = try resizeSelectionPane("skip\r\nAA\r\nBB\r\nCC\r\nDD", columns: 8, rows: 4)
        try #require(view.string == "AA\nBB\nCC\nDD")
        view.select(1..<7)
        let selected = "A\nBB\nC"
        try #require(view.selectedPlainText == selected)
        view.session.resize(columns: 8, rows: 2)
        #expect(view.string == "CC\nDD")
        #expect(view.selectedRange() == NSRange(0..<1))
        #expect(view.accessibilityVisibleCharacterRange() == NSRange(6..<11))
        try expectResizedSelection(view, selected, at: 1..<7)
        view.session.resize(columns: 8, rows: 1)
        #expect(view.string == "DD")
        #expect(view.selectedRange().length == 0)
        #expect(view.accessibilityVisibleCharacterRange() == NSRange(9..<11))
        try expectResizedSelection(view, selected, at: 1..<7)
        view.session.resize(columns: 8, rows: 5)
        #expect(view.string == "skip\nAA\nBB\nCC\nDD")
        #expect(view.selectedRange() == NSRange(6..<12))
        #expect(view.accessibilityVisibleCharacterRange() == NSRange(0..<16))
        try expectResizedSelection(view, selected, at: 6..<12)
    }

    @Test
    func prismResizeKeepsTheChosenOccurrenceAcrossHistory() throws {
        let view = try resizeSelectionPane("ABCDEFGH\r\nABCDEFGH", columns: 8, rows: 2)
        view.select(4..<8)
        try #require(view.selectedPlainText == "EFGH")
        for (width, visible) in [(4, 5..<13), (2, 9..<13)] {
            view.session.resize(columns: width, rows: 2)
            // The same suffix is visible in the second line. Matching it by
            // text would copy the right bytes from the wrong occurrence.
            #expect(view.accessibilityValue() == "EFGH\nABCDEFGH")
            #expect(view.accessibilityVisibleCharacterRange() == NSRange(visible))
            #expect(view.selectedRange().length == 0)
            #expect(view.accessibilityFrame(for: NSRange(0..<4)) == .zero)
            try expectResizedSelection(view, "EFGH", at: 0..<4)
        }
        view.session.resize(columns: 8, rows: 2)
        #expect(view.selectedRange() == NSRange(4..<8))
        try expectResizedSelection(view, "EFGH", at: 4..<8)
    }

    @Test
    func prismResizeRetiresClippedAlternateSelection() throws {
        let view = try resizeSelectionPane("\u{1b}[?1049h12界3456", columns: 8, rows: 3)
        view.select(2..<5)
        try #require(view.session.machine.alternate && view.selectedPlainText == "界34")
        let before = view.clipboard.changeCount
        for (width, first) in [(3, "12"), (8, "12界3456")] {
            view.session.resize(columns: width, rows: 3)
            #expect(view.visibleLines.first == first)
            #expect(!view.session.hasTextSelection)
            #expect(view.accessibilitySelectedText() == nil)
            #expect(view.accessibilitySelectedTextRange().length == 0)
            view.copy(nil)
            #expect(view.clipboard.changeCount == before)
            #expect(view.clipboard.string(forType: .string) == "unchanged")
        }
    }

    @Test
    func prismReflowRetiresPartlyEvictedSelection() throws {
        // Reflow makes 20,003 rows. With 20,000 history rows and two on
        // screen, the first two selected characters alone are evicted.
        let line = String(repeating: "xy", count: 20_002) + "x"
        let view = try resizeSelectionPane(line, columns: 100, rows: 2)
        view.session.scroll(by: .max)
        try #require(view.session.machine.scrolledBack == 399)
        view.select(0..<3)
        try #require(view.selectedPlainText == "xyx")
        let before = view.clipboard.changeCount
        view.session.resize(columns: 2, rows: 2)
        #expect(view.session.machine.historyCount == 20_000)
        #expect(view.string == "xy\nxy")
        #expect(view.accessibilityValue() == "xyxy")
        #expect(!view.session.hasTextSelection)
        #expect(view.accessibilitySelectedText() == nil)
        #expect(view.accessibilitySelectedTextRange().length == 0)
        view.copy(nil)
        #expect(view.clipboard.changeCount == before)
        #expect(view.clipboard.string(forType: .string) == "unchanged")
    }
}
