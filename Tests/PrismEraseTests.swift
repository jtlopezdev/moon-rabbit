// Copyright (c) 2027 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@testable import MoonRabbit

extension TerminalHostedAccessibilityTests {
    @Test
    func erasedMarginsCanChangeColorBesideAHistorySelection() throws {
        let fixture = try HostedPrism(plan: .waitingForInput)
        let view = fixture.terminal
        view.feed(text: "keep\u{1b}[44m\u{1b}[K")
        view.selectHistory(from: .init(row: 0, offset: 0), to: .init(row: 0, offset: 4))
        let original = try #require(view.historySelection)
        view.feed(text: "\u{1b}[41m\u{1b}[K")
        #expect(view.historySelection == original)
        #expect(view.selectedPlainText == "keep")
        #expect(view.accessibilitySelectedText() == "keep")
        view.copy(nil)
        #expect(view.clipboard.string(forType: .string) == "keep")
    }

    @Test
    func equalCellsOnDifferentPagesPreserveOnlyTheNormalPagesWrappedGap() throws {
        let fixture = try HostedPrism(plan: .waitingForInput)
        let view = fixture.terminal
        view.session.resize(columns: 5, rows: 2)
        let row = "A123Z\u{1b}[2G\u{1b}[44m\u{1b}[3X\u{1b}[m"
        view.feed(text: row + "\u{1b}[?1049h" + row + "\r\nZ")
        view.session.resize(columns: 4, rows: 2)
        #expect(view.accessibleOutput == "A\nZ")
        let clipped = view.session.machine.viewportContent
        view.feed(text: "\u{1b}[?1049l")
        #expect(view.session.machine.viewportContent == clipped)
        #expect(view.accessibleOutput == "A   Z")
        view.setAccessibilitySelectedTextRange(NSRange(0..<5))
        #expect(view.selectedPlainText == "A   Z")
        view.feed(text: "\u{1b}[?47h")
        #expect(view.accessibleOutput == "A\nZ")
    }

    @Test
    func erasedMarginsRepaintWithoutEnteringCopyOrAccessibility() throws {
        let fixture = try HostedPrism(plan: .waitingForInput)
        let view = fixture.terminal
        view.feed(text: "\u{1b}[?25lA old\u{1b}[3G\u{1b}[101m\u{1b}[K\u{1b}[m\r\nB")
        #expect(view.accessibleOutput == "A \nB")
        let plain = try view.erasedPixel(row: 0, column: 1)
        let last = view.columns - 1
        for column in [2, last] {
            let red = try view.erasedPixel(row: 0, column: column)
            #expect(red.red > 0.95 && red.green < 0.05 && red.blue < 0.05)
        }
        view.setAccessibilitySelectedTextRange(NSRange(0..<2))
        view.feed(text: "\u{1b}[1;3H\u{1b}[102m\u{1b}[K\u{1b}[m")
        let green = try view.erasedPixel(row: 0, column: last)
        #expect(green.green > 0.95 && green.red < 0.05 && green.blue < 0.05)
        #expect(view.selectedPlainText == "A ")
        #expect(view.accessibilitySelectedText() == "A ")
        view.feed(text: "\u{1b}[K")
        let cleared = try view.erasedPixel(row: 0, column: last)
        #expect(plain.ratio(against: cleared) < 1.05)
        #expect(view.accessibleOutput == "A \nB")
    }

    @Test
    func clippedErasedCellsPaintEvenWhenTheirTextIsOutsideTheReading() throws {
        let fixture = try HostedPrism(plan: .waitingForInput)
        let view = fixture.terminal
        view.feed(text: "\u{1b}[?1049h\u{1b}[?25lA1234567Z\u{1b}[2G\u{1b}[48;5;21m\u{1b}[7X")
        #expect(view.accessibleOutput == "A       Z")
        view.session.resize(columns: 6, rows: 2)
        #expect(view.accessibleOutput == "A")
        let blue = try view.erasedPixel(row: 0, column: 5)
        #expect(blue.blue > 0.95 && blue.red < 0.05 && blue.green < 0.05)
        view.session.resize(columns: 9, rows: 2)
        #expect(view.accessibleOutput == "A       Z")
        view.setAccessibilitySelectedTextRange(NSRange(1..<9))
        #expect(view.selectedPlainText == "       Z")
    }

    @Test
    func cursorRemainsVisibleOnAnErasedAlternateRow() throws {
        let fixture = try HostedPrism(plan: .waitingForInput)
        let view = fixture.terminal
        view.feed(text: "\u{1b}[?1049hA\r\n")
        for channel in [0, 255] {
            let rgb = "\(channel);\(channel);\(channel)"
            view.feed(text: "\u{1b}[48;2;\(rgb)m\u{1b}[K\u{1b}[m")
            #expect(view.accessibleOutput == "A")
            let fill = try view.erasedPixel(row: 1, column: 1)
            let cursor = try view.erasedPixel(row: 1, column: 0, cursor: true)
            #expect(abs(fill.red * 255 - Double(channel)) < 1)
            #expect(cursor.ratio(against: fill) >= TerminalContrast.nonTextMinimum)
        }
    }
}

extension PrismTerminalView {
    fileprivate func erasedPixel(row: Int, column: Int, cursor: Bool = false) throws
        -> TerminalContrast
    {
        let cell = gridCellSize
        let crop = NSRect(
            x: CGFloat(column) * cell.width, y: CGFloat(row) * cell.height,
            width: cell.width, height: cell.height)
        let pixels = try renderedTerminal(crop: crop.integral)
        let x = cursor ? 1 : pixels.pixelsWide / 2
        return try contrastColor(#require(pixels.colorAt(x: x, y: pixels.pixelsHigh / 2)))
    }
}
