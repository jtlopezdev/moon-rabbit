// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Carbon.HIToolbox
import MoonPrism

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func livePrismSeparatesLeftMetaAndRightOptionText() throws {
        let (view, _) = try focusedPrismWindow(320, 140)
        let left = NSEvent.ModifierFlags(rawValue: UInt(NX_DEVICELALTKEYMASK)).union(.option)
        let right = NSEvent.ModifierFlags(rawValue: UInt(NX_DEVICERALTKEYMASK)).union(.option)
        var input = [LiveInput]()
        view.onInput = { input.append($0) }
        try view.press("∫", base: "b", code: kVK_ANSI_B, flags: left)
        try view.press("∫", base: "b", code: kVK_ANSI_B, flags: right)
        try view.press("\u{f703}", code: kVK_RightArrow, flags: right)
        view.optionAsMetaKey = false
        try view.press("∫", base: "b", code: kVK_ANSI_B, flags: left)
        try view.press("\u{f702}", code: kVK_LeftArrow, flags: left)
        try view.press("\u{7f}", code: kVK_Delete, flags: right)
        #expect(
            input == [
                .bytes([27, 98]), .bytes(Array("∫".utf8)), .bytes([27, 102]),
                .bytes(Array("∫".utf8)), .bytes([27, 98]), .bytes([27, 127]),
            ])
    }

    @Test
    func livePrismMenuCopiesWholeAndDisjointSelectionsWithoutTypingOrCutting() throws {
        let view = PrismTerminalView(420, 140)
        let clipboard = privatePasteboard()
        view.clipboard = clipboard
        try focusedPrismWindow(for: view)
        var input = [LiveInput]()
        view.onInput = { input.append($0) }
        let wide = [prismCell("🐇", width: 2), prismCell("", width: 0)]
        view.show([wide + prismLine("XY")], cursor: nil)
        #expect(view.selectedPlainText == nil)
        view.selectAll(nil)
        try checkPrismMenuCopy(view, expected: "🐇XY")
        view.selectedRanges = prismRanges(0..<2, 3..<4)
        try checkPrismMenuCopy(view, expected: "🐇\nY")
        view.select(2..<2)
        #expect(view.selectedPlainText == nil)
        try view.press("o", code: kVK_ANSI_O, flags: [.command, .option])
        #expect(input.isEmpty)
        #expect(view.string == "🐇XY")
    }

    private func checkPrismMenuCopy(_ view: PrismTerminalView, expected: String) throws {
        #expect(view.selectedPlainText == expected)
        let cut = NSMenuItem(
            title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        #expect(!view.validateMenuItem(cut))
        let menu = NSMenu()
        let item = menu.addItem(
            withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        item.target = view
        let copy = try prismKey("c", code: kVK_ANSI_C, flags: .command)
        #expect(menu.performKeyEquivalent(with: copy))
        #expect(view.clipboard.string(forType: .string) == expected)
    }

    @Test
    func livePrismDelayedSelectionCanResolveTheCurrentWindow() throws {
        let (view, window) = try focusedPrismWindow(380, 160)
        view.showRows("A")
        let context = try #require(view.inputContext)
        let client = try #require(context.client as? PrismViewComposition)
        let document = window.convertToScreen(view.convert(view.visibleRect, to: nil))
        #expect(context.client.documentVisibleRect == document)
        let caret = try #require(context.client.unionRectInVisibleSelectedRange)
        #expect(caret.width == 0 && caret.height == view.cursorRect.height)
        view.selectAll(nil)
        let selection = try #require(context.client.unionRectInVisibleSelectedRange)
        #expect(selection.width > 0 && document.intersects(selection))
        if #available(macOS 15.4, *) { context.textInputClientDidUpdateSelection() }
        #expect(client.nextResponder === view)
        #expect(!client.acceptsFirstResponder)
        #expect(!client.isAccessibilityElement())
        #expect(client.window === window)
        window.contentView = nil
        #expect(client.window == nil)
        #expect(context.client.documentVisibleRect == .zero)
        #expect(context.client.unionRectInVisibleSelectedRange == .zero)
    }

    @Test
    func livePrismCompositionLeavesDisplayAndSelectionAloneUntilCommit() throws {
        let (view, window) = try focusedPrismWindow(380, 160)
        var input = [LiveInput]()
        view.onInput = { input.append($0) }
        view.show([[prismCell("$"), prismCell("")]], cursor: (0, 1))
        let client = try #require(view.inputContext?.client)
        let unset = NSRange(location: NSNotFound, length: 0)
        client.setMarkedText(
            "ni", selectedRange: NSRange(2..<2), replacementRange: unset)
        #expect(client.hasMarkedText())
        #expect(client.markedRange() == NSRange(0..<2))
        #expect(client.selectedRange().location == 2)
        #expect(view.string == "$" && input.isEmpty)
        let proposed = NSRange(0..<4)
        #expect(
            client.attributedSubstring(forProposedRange: proposed, actualRange: nil)?.string
                == "ni")
        let anchor = client.firstRect(forCharacterRange: proposed, actualRange: nil)
        #expect(window.frame.intersects(anchor))
        let pixels = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: pixels)
        client.insertText(NSAttributedString(string: "你"), replacementRange: unset)
        #expect(input == [.bytes(Array("你".utf8))])
        #expect(!client.hasMarkedText() && view.string == "$")
    }

    @Test
    func livePrismCancelsCompositionOnEscapeAndFocusLoss() throws {
        let (view, window) = try focusedPrismWindow(370, 180)
        var input = [LiveInput]()
        var paste = [String]()
        view.onInput = { input.append($0) }
        view.onPaste = { paste.append($0) }
        let client = try #require(view.inputContext?.client)
        let unset = NSRange(location: NSNotFound, length: 0)
        client.insertText("a\nb", replacementRange: unset)
        #expect(paste == ["a\nb"])
        client.setMarkedText("pre", selectedRange: unset, replacementRange: unset)
        let escape = try prismKey("\u{1b}", code: kVK_Escape)
        view.keyDown(with: escape)
        #expect(!client.hasMarkedText() && input.isEmpty)
        view.keyDown(with: escape)
        #expect(input == [.bytes([27])])
        let marked = NSAttributedString(string: "kai")
        client.setMarkedText(marked, selectedRange: NSRange(3..<3), replacementRange: unset)
        try #require(window.makeFirstResponder(nil))
        #expect(!client.hasMarkedText())
        client.insertText("開", replacementRange: unset)
        #expect(input == [.bytes([27])])
        view.keyDown(with: escape)
        #expect(input == [.bytes([27])])
    }

    @Test
    func livePrismDiscardsPendingInputWhenTheChildExits() throws {
        let (view, _) = try focusedPrismWindow(380, 160)
        var input = [LiveInput]()
        view.onInput = { input.append($0) }
        let client = try #require(view.inputContext?.client)
        let unset = NSRange(location: NSNotFound, length: 0)
        #expect(client.validAttributesForMarkedText().isEmpty)
        #expect(client.characterIndex(for: .zero) == NSNotFound)
        #expect(client.attributedSubstring(forProposedRange: unset, actualRange: nil) == nil)
        client.setMarkedText("pre", selectedRange: unset, replacementRange: unset)
        view.show([[prismCell("$")]], cursor: (0, 0))
        #expect(client.hasMarkedText())
        client.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        view.onInput = nil
        #expect(!client.hasMarkedText())
        client.insertText("old", replacementRange: unset)
        #expect(input.isEmpty)
    }
}
