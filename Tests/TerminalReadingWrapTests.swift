// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import AppKitTesting
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func retainedWrappingIsLocalAndKeepsFindAndCopy() throws {
        let prefix = String(repeating: "12345678  ", count: 16)
        let text = prefix + "first\n" + prefix + "second"
        let reader = KeptTextFixture(text, visible: false)
        let sibling = KeptTextFixture(text, visible: false)
        defer {
            sibling.close()
            reader.close()
        }
        let host = try AppKitHost(window: reader.window)
        defer { host.close() }
        reader.window.reading.searchField.stringValue = "first"
        reader.find(.next)
        let selected = reader.selection
        try #require(selected == NSRange(location: prefix.utf16.count, length: 5))
        let wrap = host.byRole(.checkBox, name: "Wrap lines")
        #expect(try wrap.read().checkState == .on)
        try wrap.exactlyOne().press(requiringCenterHit: true)
        #expect(try wrap.read().checkState == .off)
        #expect(reader.selection == selected)
        #expect(reader.window.reading.searchField.stringValue == "first")
        #expect(reader.window.firstResponder === reader.window.reading.textView)
        #expect(sibling.window.reading.textView.enclosingScrollView?.hasHorizontalScroller == false)
        try checkColumnSearch(reader, text: text, host: host)
    }

    private func checkColumnSearch(_ reader: KeptTextFixture, text: String, host: AppKitHost) throws
    {
        let view = reader.window.reading.textView
        let scroll = try #require(view.enclosingScrollView)
        #expect(scroll.documentVisibleRect.minX > 0)
        view.scroll(.zero)
        try #require(scroll.documentVisibleRect.minX == 0)
        reader.window.reading.searchField.stringValue = "second"
        reader.find(.next)
        let selected = NSRange(location: text.utf16.count - 6, length: 6)
        #expect(reader.selection == selected)
        #expect(scroll.documentVisibleRect.minX > 0, layoutDetails(view))
        view.copy(nil)
        #expect(reader.board.string(forType: .string) == "second")
        try host.byRole(.checkBox, name: "Wrap lines").exactlyOne().press()
        #expect(reader.selection == selected)
        #expect(scroll.documentVisibleRect.minX == 0)
        #expect(view.frame.width == scroll.contentSize.width)
        view.selectAll(nil)
        view.copy(nil)
        #expect(reader.board.string(forType: .string) == text)
    }

    @Test
    func retainedWrapShortcutKeepsTheActiveResponder() throws {
        let reader = KeptTextFixture(String(repeating: "column ", count: 40), visible: false)
        defer { reader.close() }
        let window = reader.window
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.command, .option], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "¬",
                charactersIgnoringModifiers: "l", isARepeat: false, keyCode: UInt16(kVK_ANSI_L)))
        let wrap = host.byRole(.checkBox, name: "Wrap lines")
        #expect(window.performKeyEquivalent(with: event))
        #expect(try wrap.read().checkState == .off)
        #expect(window.firstResponder === window.reading.textView)
        reader.find(.showFindPanel)
        let editor = try #require(window.reading.searchField.currentEditor())
        try host.typePrintableASCII("column")
        #expect(window.performKeyEquivalent(with: event))
        #expect(try wrap.read().checkState == .on)
        #expect(window.firstResponder === editor)
        #expect(window.reading.searchField.stringValue == "column")
    }

    @Test(arguments: [false, true])
    func retainedWrapKeepsTheScrolledRow(hasDistantSelection: Bool) throws {
        let row = String(repeating: "12345678  ", count: 16) + "long row\n"
        let reader = KeptTextFixture(String(repeating: row, count: 400), visible: false)
        defer { reader.close() }
        let window = reader.window
        let host = try AppKitHost(window: window)
        defer { host.close() }
        window.setContentSize(window.contentMinSize)
        window.contentView?.layoutSubtreeIfNeeded()
        let view = window.reading.textView
        let width = row.utf16.count
        if hasDistantSelection { view.setSelectedRange(NSRange(location: 5, length: 3)) }
        let selection = view.selectedRange()
        view.scrollRangeToVisible(NSRange(location: width * 180, length: 2))
        func topRow() -> Int {
            let point = NSPoint(x: view.textContainerInset.width, y: view.visibleRect.minY + 1)
            return view.characterIndexForInsertion(at: point) / width
        }
        let rowBefore = topRow()
        try #require(rowBefore > 0)
        let wrap = host.byRole(.checkBox, name: "Wrap lines")
        for _ in 0..<6 {
            try wrap.exactlyOne().press()
            #expect(topRow() == rowBefore)
            #expect(view.selectedRange() == selection)
        }
    }

    @Test
    func retainedWrapReflowsOnResize() throws {
        let text = String(repeating: "column ", count: 13) + "tail"
        let reader = KeptTextFixture(text, visible: false)
        defer { reader.close() }
        let window = reader.window
        let host = try AppKitHost(window: window)
        defer { host.close() }
        let view = window.reading.textView
        window.setContentSize(window.contentMinSize)
        #expect(window.contentLayoutRect.width == 340)
        window.reading.searchField.stringValue = "missing"
        reader.find(.next)
        let tail = NSRange(location: text.utf16.count - 4, length: 4)
        try #require(try sameRow(view, tail) == false)
        let wrap = host.byRole(.checkBox, name: "Wrap lines")
        try wrap.exactlyOne().press(requiringCenterHit: true)
        #expect(view.visibleRect.minX == 0)
        #expect(try sameRow(view, tail))
        window.setContentSize(NSSize(width: 920, height: 200))
        #expect(try sameRow(view, tail))
        try wrap.exactlyOne().press()
        #expect(try sameRow(view, tail))
        window.setContentSize(window.contentMinSize)
        #expect(try !sameRow(view, tail))
        #expect(view.string == text)
    }

    private func sameRow(_ view: NSTextView, _ tail: NSRange) throws -> Bool {
        view.window?.contentView?.layoutSubtreeIfNeeded()
        let start = NSRange(location: 0, length: 1)
        // AppKit can return .zero for an offscreen character. Reveal both ends independently.
        view.scrollRangeToVisible(start)
        let first = view.firstRect(forCharacterRange: start, actualRange: nil)
        view.scrollRangeToVisible(tail)
        let last = view.firstRect(forCharacterRange: tail, actualRange: nil)
        try #require(first.height > 0 && last.height > 0, layoutDetails(view))
        return first.midY == last.midY
    }

    private func layoutDetails(_ view: NSTextView) -> Comment {
        "Frame \(view.frame), visible \(view.visibleRect), maximum \(view.maxSize), container \(view.textContainer?.size ?? .zero)"
    }
}
