// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func prismAccessibilityLineAndSelectionUseTheSameJoinedText() {
        let view = wrappedTextView()
        #expect(view.accessibilityValue() == "abcdef\nXYZ")
        #expect(view.accessibilityRange(forLine: 0) == NSRange(location: 0, length: 7))
        #expect(view.accessibilityRange(forLine: 1) == NSRange(location: 7, length: 3))
        #expect(view.accessibilityLine(for: 5) == 0)
        #expect(view.accessibilityLine(for: 9) == 1)
        for (index, text) in [(0, "abc"), (3, "def"), (7, "XYZ"), (2, "cde")] {
            let range = NSRange(location: index, length: 3)
            view.setAccessibilitySelectedTextRange(range)
            #expect(view.accessibilitySelectedTextRange() == range)
            #expect(view.accessibilitySelectedText() == text)
            #expect(view.accessibilityAttributedString(for: range)?.string == text)
            #expect(view.accessibilityInsertionPointLineNumber() == (index == 7 ? 1 : 0))
            #expect(view.accessibilityRange(for: index) == NSRange(location: index, length: 1))
        }
    }

    @Test
    func prismAccessibilityStyleAndRTFUseTheSameLogicalRange() throws {
        let view = wrappedTextView()
        view.show(
            [[PrismViewCell(text: "a")], [PrismViewCell(text: "b", underline: true)]],
            cursor: nil, joins: [false, true])
        let range = NSRange(location: 1, length: 1)
        #expect(view.accessibilityStyleRange(for: 1) == range)
        #expect(view.accessibilityStyleRange(for: 2).location == NSNotFound)
        let data = try #require(view.accessibilityRTF(for: range))
        #expect(NSAttributedString(rtf: data, documentAttributes: nil)?.string == "b")
    }

    @Test
    func prismAccessibilityHandlesMultipleRangesAndRejectsUnknownPositions() {
        let view = wrappedTextView()
        let ranges = [NSRange(location: 3, length: 2), NSRange(location: 7, length: 3)]
            .map { NSValue(range: $0) }
        view.setAccessibilitySelectedTextRanges(ranges)
        #expect(view.accessibilitySelectedTextRanges() == ranges)
        #expect(view.selectedPlainText == "de\nXYZ")
        let invalid = NSRange(location: NSNotFound, length: 0)
        view.setAccessibilitySelectedTextRange(invalid)
        view.setAccessibilitySelectedTextRanges([NSValue(range: invalid)])
        #expect(view.accessibilitySelectedTextRanges() == ranges)
        #expect(view.accessibilityRange(forLine: 2) == invalid)
        #expect(view.accessibilityRange(for: 11) == invalid)
        #expect(view.accessibilityLine(for: -1) == NSNotFound)
        #expect(view.accessibilityFrame(for: invalid) == .zero)
        #expect(view.accessibilityAttributedString(for: invalid) == nil)
    }

    @Test
    func prismAccessibilityLocatesTextOnTheOtherSideOfASoftWrap() throws {
        let view = wrappedTextView()
        let window = NSWindow(
            contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = view
        try #require(window.makeFirstResponder(view))
        view.layoutSubtreeIfNeeded()
        let range = NSRange(location: 4, length: 1)
        let frame = view.accessibilityFrame(for: range)
        try #require(!frame.isEmpty)
        let center = NSPoint(x: frame.midX, y: frame.midY)
        #expect(view.accessibilityRange(for: center) == range)
        #expect(view.accessibilityString(for: range) == "e")
        let point = view.convert(window.convertPoint(fromScreen: center), from: nil)
        let cell = view.minimumViewportSize
        #expect(abs(point.x - cell.width * 0.75) < 1)
        #expect(abs(point.y - cell.height * 1.5) < 1)
    }

    private func wrappedTextView() -> PrismTerminalView {
        let view = PrismTerminalView(frame: NSRect(x: 0, y: 0, width: 260, height: 180))
        let lines = ["abc", "def", "XYZ"].map { row in
            row.map { PrismViewCell(text: String($0)) }
        }
        view.show(lines, cursor: nil, joins: [false, true, false])
        return view
    }
}
