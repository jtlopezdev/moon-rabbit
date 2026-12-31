// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalWindowTests {
    // The first visible row continues a wrap. Its two concealed cells occupy
    // three columns. A source separator and a literal replacement glyph then
    // look identical in TextKit but must remain distinct in the passage.
    private func historyReadingPane() throws -> PrismTerminalView {
        let host = try HostedPrism(plan: .waitingForInput).scoped()
        let view = host.terminal
        try #require(view.clipboard.name != .general && view.findPasteboard.name != .find)
        view.session.resize(columns: 8, rows: 3)
        view.feed(
            text: "\u{1b}[2J\u{1b}[H\u{1b}[3Jgone\r\n\u{1b}[31mA\u{1b}[me\u{301}界1234"
                + "B\u{1b}[8m界x\u{1b}[28mC\r\nm\u{2028}�\r\ntail\r\ndo😀e")
        view.session.scroll(by: 1)
        try #require(view.session.machine.historyCount == 3)
        try #require(view.string == "B   C\nm��\ntail")
        return view
    }

    private func selectAcrossHistory(_ view: PrismTerminalView) {
        view.selectHistory(from: .init(row: 1, offset: 1), to: .init(row: 5, offset: 2))
    }

    @Test
    func prismHistorySelectionSharesOneDocumentWithAccessibilityAndCopy() throws {
        let view = try historyReadingPane()
        let board = view.clipboard
        let before = board.changeCount
        selectAcrossHistory(view)
        let expected = "e\u{301}界1234B   C\nm\u{2028}�\ntail\ndo"
        let document = "A" + expected + "😀e"
        let selection = NSRange(location: 1, length: expected.utf16.count)
        #expect(view.accessibilityValue()?.utf8.elementsEqual(document.utf8) == true)
        #expect(view.accessibilityNumberOfCharacters() == document.utf16.count)
        #expect(view.accessibilityVisibleCharacterRange() == NSRange(8..<22))
        #expect(view.accessibilitySelectedTextRange() == selection)
        #expect(view.accessibilitySelectedTextRanges() == [NSValue(range: selection)])
        #expect(view.accessibilitySelectedText()?.utf8.elementsEqual(expected.utf8) == true)
        #expect(view.accessibilityString(for: selection)?.utf8.elementsEqual(expected.utf8) == true)
        let styled = try #require(view.accessibilityAttributedString(for: selection))
        #expect(styled.string.utf8.elementsEqual(expected.utf8))
        #expect(styled.attribute(.terminalSeparator, at: 14, effectiveRange: nil) == nil)
        #expect(board.changeCount == before)
        view.copy(nil)
        #expect(board.string(forType: .string)?.utf8.elementsEqual(expected.utf8) == true)
        let service = privatePasteboard()
        try #require(view.writeSelection(to: service, types: [.string]))
        #expect(service.string(forType: .string)?.utf8.elementsEqual(expected.utf8) == true)
    }

    @Test
    func prismHistorySelectionMapsOnlyVisibleGeometry() throws {
        let view = try historyReadingPane()
        view.layoutSubtreeIfNeeded()
        let first = view.accessibilityFrame(for: NSRange(0..<1))
        let middle = view.accessibilityFrame(for: NSRange(6..<7))
        try #require(!first.isEmpty && !middle.isEmpty)
        selectAcrossHistory(view)
        #expect(view.accessibilityFrame(for: NSRange(0..<8)) == .zero)
        #expect(view.accessibilityFrame(for: NSRange(23..<28)) == .zero)
        #expect(view.accessibilityFrame(for: NSRange(0..<9)) == first)
        #expect(view.accessibilityFrame(for: NSRange(14..<15)) == middle)
        let center = NSPoint(x: middle.midX, y: middle.midY)
        #expect(view.accessibilityRange(for: center) == NSRange(14..<15))
        #expect(view.accessibilityRange(for: 2) == NSRange(1..<3))
        #expect(view.accessibilityRange(for: 26) == NSRange(25..<27))
        #expect(view.accessibilityStyleRange(for: 0) == NSRange(0..<1))
        #expect(view.accessibilityStyleRange(for: 28).location == NSNotFound)
        #expect(view.accessibilityRange(forLine: 0) == NSRange(0..<14))
        #expect(view.accessibilityLine(for: 8) == 0)
        #expect(view.accessibilityInsertionPointLineNumber() == 0)
        try checkHistorySlices(view)
    }

    private func checkHistorySlices(_ view: PrismTerminalView) throws {
        let slices = [
            (7..<9, "4B"), (13..<14, "\n"), (15..<17, "\u{2028}�"), (22..<22, ""), (25..<27, "😀"),
        ]
        for (span, expected) in slices {
            let styled = try #require(view.accessibilityAttributedString(for: NSRange(span)))
            #expect(styled.string.utf8.elementsEqual(expected.utf8))
            let style = view.accessibilityStyleRange(for: span.lowerBound)
            #expect(NSLocationInRange(span.lowerBound, style))
        }
        #expect(view.accessibilityAttributedString(for: NSRange(25..<26)) == nil)
        #expect(view.accessibilityAttributedString(for: NSRange(27..<29)) == nil)
        let rich = try #require(view.accessibilityRTF(for: NSRange(7..<9)))
        #expect(NSAttributedString(rtf: rich, documentAttributes: nil)?.string == "4B")
    }

    @Test
    func prismHistorySelectionValidatesAccessibilityEdits() throws {
        let view = try historyReadingPane()
        selectAcrossHistory(view)
        let original = view.accessibilitySelectedTextRange()
        view.setAccessibilitySelectedTextRange(NSRange(location: 1, length: .max))
        view.setAccessibilitySelectedTextRange(NSRange(25..<26))
        view.setAccessibilitySelectedTextRanges(prismRanges(1..<3, 14..<15))
        #expect(view.accessibilitySelectedTextRange() == original)
        view.setAccessibilitySelectedTextRanges(prismRanges(1..<3))
        #expect(view.accessibilitySelectedText()?.utf8.elementsEqual("e\u{301}".utf8) == true)
        #expect(view.accessibilitySelectedTextRange() == NSRange(1..<3))
        view.setAccessibilitySelectedTextRange(NSRange(3..<9))
        #expect(view.accessibilitySelectedText() == "界1234B")
        #expect(view.accessibilitySelectedTextRange() == NSRange(3..<9))
        view.setAccessibilitySelectedTextRanges(prismRanges(8..<9, 14..<15))
        #expect(view.historySelection == nil)
        #expect(view.accessibilitySelectedText() == "B\nm")
        #expect(view.accessibilitySelectedTextRanges() == prismRanges(0..<1, 6..<7))
        #expect(view.accessibilityVisibleCharacterRange() == NSRange(0..<14))
        selectAcrossHistory(view)
        view.setAccessibilitySelectedTextRange(NSRange(14..<14))
        #expect(view.historySelection == nil)
        #expect(view.accessibilitySelectedTextRange() == NSRange(6..<6))
        #expect(view.accessibilitySelectedText() == nil)
    }

    @Test
    func prismHistorySelectionReadsPastTheVisibleEnd() throws {
        let view = try historyReadingPane()
        view.session.scroll(by: 2)
        view.selectHistory(from: .init(row: 5, offset: 5), to: .init(row: 5, offset: 0))
        let range = NSRange(28..<33)
        #expect(view.accessibilitySelectedText() == "do😀e")
        #expect(view.accessibilitySelectedTextRange() == range)
        #expect(view.accessibilityVisibleCharacterRange() == NSRange(0..<18))
        #expect(view.accessibilityFrame(for: range) == .zero)
        #expect(view.accessibilityInsertionPointLineNumber() == 4)
        #expect(view.accessibilityRange(forLine: 4) == range)
        #expect(view.accessibilityLine(for: range.location) == 4)
        view.copy(nil)
        #expect(view.clipboard.string(forType: .string) == "do😀e")
        let service = privatePasteboard()
        try #require(view.writeSelection(to: service, types: [.string]))
        #expect(service.string(forType: .string) == "do😀e")
        view.session.scroll(by: -1)
        #expect(view.accessibilitySelectedTextRange() == NSRange(23..<28))
        #expect(view.accessibilityVisibleCharacterRange() == NSRange(0..<17))
        view.session.scroll(by: -2)
        #expect(view.accessibilitySelectedTextRange() == NSRange(9..<14))
        #expect(view.accessibilityVisibleCharacterRange() == NSRange(0..<14))
        #expect(view.accessibilitySelectedText() == "do😀e")
    }
}
