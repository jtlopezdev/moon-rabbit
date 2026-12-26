// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func textPresentationSymbolLeavesTheFortiethCellVisible() async throws {
        let fixture = SelectionFixture(plan: symbolOutput())
        defer { fixture.close() }
        let app = fixture.app
        let owner = try #require(app.delegate.controllers.first?.window)
        let tab = try await openProgramBadgeTestTab(from: owner, in: app)
        let window = try #require(tab.terminalWindow)
        app.delegate.windowSelection = {
            TerminalWindowSelection(key: window, main: window, ordered: [window])
        }
        window.setContentSize(NSSize(width: 720, height: 482))
        window.appearance = NSAppearance(named: .darkAqua)
        window.setCustomTabTitle("Terminal")
        try app.press("d", keyCode: 2, in: window)
        let pane = tab.prism
        try await waitFor("the split to receive the sample rows") {
            pane.string.contains("X Rate limiting is the likely cause. The")
        }
        try #require(tab.terminalPanes.count == 2 && window.tabGroup?.windows.count == 2)
        try checkSymbolLine(in: pane, board: fixture.board)
        try captureReview(window, name: "forty-columns")
    }

    private func checkSymbolLine(in pane: PrismTerminalView, board: NSPasteboard) throws {
        let line = "⏺ Rate limiting is the likely cause. The"
        let range = (pane.string as NSString).range(of: line)
        try #require(range.location != NSNotFound)
        try checkLastCell(in: pane, line: range)
        pane.setSelectedRange(range)
        #expect(pane.accessibilitySelectedText() == line)
        pane.clipboard = board
        pane.copy(nil)
        #expect(board.string(forType: .string) == line)
    }

    private func symbolOutput() -> ShellLaunchPlan {
        shellFixture(
            #"""
            /bin/stty raw -echo || exit 1
            printf '\033[2J\033[H⏺ Rate limiting is the likely cause. The\r\n'
            printf 'X Rate limiting is the likely cause. The\r\n'
            IFS= read -r finish
            """#)
    }

    @Test
    func repeatedOneCellSymbolsKeepEveryRowInsideTheViewport() throws {
        let pane = PrismTerminalView(frame: NSRect(x: 0, y: 0, width: 327, height: 340))
        let layout = try #require(pane.layoutManager)
        let container = try #require(pane.textContainer)
        for size: CGFloat in [9, 13, 18, 24, 32] {
            let font = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
            pane.applyFont(font)
            let cell = PrismViewPaint(font: font, theme: .moonRabbit, dark: true).cell
            let count = pane.columns - 1
            let line =
                Array(repeating: PrismViewCell(text: "⏺"), count: count) + [
                    PrismViewCell(text: "e")
                ]
            pane.show(Array(repeating: line, count: pane.rows), cursor: (pane.rows - 1, count))
            layout.ensureLayout(for: container)
            let last = layout.glyphIndexForCharacter(at: pane.string.utf16.count - 1)
            let end = layout.location(forGlyphAt: last)
            let rect = layout.lineFragmentRect(forGlyphAt: last, effectiveRange: nil)
            #expect(abs(end.x - CGFloat(count) * cell.width) < 0.5)
            #expect(rect.minY == pane.cursorRect.minY)
            #expect(rect.maxY <= pane.bounds.height)
            #expect(rect.height == cell.height)
        }
    }

    @Test
    func explicitEmojiAndTextVariantsKeepTheirOriginalCellsAndScalars() throws {
        let pane = PrismTerminalView(frame: NSRect(x: 0, y: 0, width: 330, height: 50))
        let face = TerminalFontPreference.systemFont
        let cell = ("M" as NSString).size(withAttributes: [.font: face]).width
        let layout = try #require(pane.layoutManager)
        let container = try #require(pane.textContainer)
        for (symbol, width) in [
            ("⏺", 1), ("❤", 1), ("⏺\u{fe0e}", 1), ("⏺\u{fe0f}", 2), ("e\u{301}", 1),
            ("界", 2), ("👩‍💻", 2),
        ] {
            let first = PrismViewCell(text: symbol, width: width)
            pane.show([[first, PrismViewCell(text: "A")]], cursor: nil)
            layout.ensureLayout(for: container)
            let index = layout.glyphIndexForCharacter(at: symbol.utf16.count)
            let x = layout.location(forGlyphAt: index).x
            #expect(abs(x - cell * CGFloat(width)) < 0.5, "Column after \(symbol)")
            #expect(pane.string.utf8.elementsEqual((symbol + "A").utf8))
        }
    }

    private func checkLastCell(in pane: PrismTerminalView, line: NSRange) throws {
        let layout = try #require(pane.layoutManager)
        let container = try #require(pane.textContainer)
        layout.ensureLayout(for: container)
        let last = layout.glyphIndexForCharacter(at: NSMaxRange(line) - 1)
        let glyph = layout.location(forGlyphAt: last)
        let normal = layout.glyphIndexForCharacter(at: NSMaxRange(line) + line.length)
        let other = layout.location(forGlyphAt: normal)
        let advance = ("M" as NSString).size(withAttributes: [
            .font: TerminalFontPreference.systemFont
        ]).width
        #expect(abs(glyph.x - 39 * advance) < 0.5)
        #expect(glyph.x + advance <= pane.bounds.width)
        #expect(abs(glyph.x - other.x) < 0.5)
        let next = layout.lineFragmentRect(forGlyphAt: normal, effectiveRange: nil)
        #expect(next.minY == pane.minimumViewportSize.height)
        let rect = layout.boundingRect(
            forGlyphRange: NSRange(location: last, length: 1), in: container)
        #expect(rect.width >= advance - 0.5)
        #expect(pane.bounds.contains(rect))
    }
}
