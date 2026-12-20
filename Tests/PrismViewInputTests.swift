// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import Carbon.HIToolbox
    import Testing

    @testable import MoonRabbit

    extension TerminalWindowTests {
        @Test
        func livePrismSeparatesLeftMetaAndRightOptionText() throws {
            let view = PrismTerminalView(frame: CGRect(x: 0, y: 0, width: 320, height: 140))
            let window = try focusedPrismWindow(for: view)
            defer { window.close() }
            let left = NSEvent.ModifierFlags(rawValue: UInt(NX_DEVICELALTKEYMASK)).union(.option)
            let right = NSEvent.ModifierFlags(rawValue: UInt(NX_DEVICERALTKEYMASK)).union(.option)
            var input = [[UInt8]]()
            view.onInput = { input.append($0) }
            view.keyDown(with: try prismOption("∫", base: "b", code: kVK_ANSI_B, flags: left))
            view.keyDown(with: try prismOption("∫", base: "b", code: kVK_ANSI_B, flags: right))
            view.keyDown(
                with: try prismOption(
                    "\u{f703}", base: "\u{f703}", code: kVK_RightArrow, flags: right))
            view.optionAsMetaKey = false
            view.keyDown(with: try prismOption("∫", base: "b", code: kVK_ANSI_B, flags: left))
            view.keyDown(
                with: try prismOption(
                    "\u{f702}", base: "\u{f702}", code: kVK_LeftArrow, flags: left))
            view.keyDown(
                with: try prismOption("\u{7f}", base: "\u{7f}", code: kVK_Delete, flags: right))
            #expect(
                input == [
                    [27, 98], Array("∫".utf8), [27, 102], Array("∫".utf8), [27, 98], [27, 127],
                ])
        }

        @Test
        func livePrismKeepsCommandsAndCutOutOfThePTY() throws {
            let view = PrismTerminalView(frame: CGRect(x: 0, y: 0, width: 420, height: 140))
            let clipboard = NSPasteboard.withUniqueName()
            defer { clipboard.releaseGlobally() }
            view.clipboard = clipboard
            let window = try focusedPrismWindow(for: view)
            defer { window.close() }
            var input = [[UInt8]]()
            view.onInput = { input.append($0) }
            view.show([[PrismViewCell(text: "X")]], cursor: nil)
            view.selectAll(nil)
            let cut = NSMenuItem(
                title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
            #expect(!view.validateMenuItem(cut))
            let menu = NSMenu()
            let item = menu.addItem(
                withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
            item.target = view
            let copy = try prismOption("c", base: "c", code: kVK_ANSI_C, flags: .command)
            #expect(menu.performKeyEquivalent(with: copy))
            #expect(clipboard.string(forType: .string) == "X")
            view.keyDown(
                with: try prismOption("o", base: "o", code: kVK_ANSI_O, flags: [.command, .option]))
            #expect(input.isEmpty)
            #expect(view.string == "X")
        }

        @Test
        func livePrismDiscontiguousSelectionMatchesMenuCopy() throws {
            let view = PrismTerminalView(frame: CGRect(x: 0, y: 0, width: 420, height: 140))
            let clipboard = NSPasteboard.withUniqueName()
            defer { clipboard.releaseGlobally() }
            view.clipboard = clipboard
            let window = try focusedPrismWindow(for: view)
            defer { window.close() }
            let first = [PrismViewCell(text: "🐇", width: 2), PrismViewCell(text: "", width: 0)]
            view.show([first + [PrismViewCell(text: "X"), PrismViewCell(text: "Y")]], cursor: nil)
            #expect(view.selectedPlainText == nil)
            view.selectedRanges = [
                NSValue(range: NSRange(location: 0, length: 2)),
                NSValue(range: NSRange(location: 3, length: 1)),
            ]
            #expect(view.selectedPlainText == "🐇\nY")
            let menu = NSMenu()
            let item = menu.addItem(
                withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
            item.target = view
            let copy = try prismOption("c", base: "c", code: kVK_ANSI_C, flags: .command)
            #expect(menu.performKeyEquivalent(with: copy))
            #expect(clipboard.string(forType: .string) == "🐇\nY")
            view.setSelectedRange(NSRange(location: 2, length: 0))
            #expect(view.selectedPlainText == nil)
        }

        @Test
        func livePrismDelayedSelectionCanResolveTheCurrentWindow() throws {
            let view = PrismTerminalView(frame: CGRect(x: 0, y: 0, width: 380, height: 160))
            let window = try focusedPrismWindow(for: view)
            defer { window.close() }
            view.show([[PrismViewCell(text: "A")]], cursor: nil)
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
            let view = PrismTerminalView(frame: CGRect(x: 0, y: 0, width: 380, height: 160))
            let window = try focusedPrismWindow(for: view)
            defer { window.close() }
            var input = [[UInt8]]()
            view.onInput = { input.append($0) }
            view.show([[PrismViewCell(text: "$"), PrismViewCell(text: "")]], cursor: (0, 1))
            let client = try #require(view.inputContext?.client)
            let unset = NSRange(location: NSNotFound, length: 0)
            client.setMarkedText(
                "ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: unset)
            #expect(client.hasMarkedText())
            #expect(client.markedRange() == NSRange(location: 0, length: 2))
            #expect(client.selectedRange().location == 2)
            #expect(view.string == "$" && input.isEmpty)
            let proposed = NSRange(location: 0, length: 4)
            #expect(
                client.attributedSubstring(forProposedRange: proposed, actualRange: nil)?.string
                    == "ni")
            let anchor = client.firstRect(forCharacterRange: proposed, actualRange: nil)
            #expect(window.frame.intersects(anchor))
            let pixels = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: pixels)
            client.insertText(NSAttributedString(string: "你"), replacementRange: unset)
            #expect(input == [Array("你".utf8)])
            #expect(!client.hasMarkedText() && view.string == "$")
        }

        @Test
        func livePrismCompositionCancelsWhenThePaneLosesFocus() throws {
            let view = PrismTerminalView(frame: CGRect(x: 0, y: 0, width: 370, height: 180))
            let window = try focusedPrismWindow(for: view)
            defer { window.close() }
            var input = [[UInt8]]()
            var paste = [String]()
            view.onInput = { input.append($0) }
            view.onPaste = { paste.append($0) }
            let client = try #require(view.inputContext?.client)
            let unset = NSRange(location: NSNotFound, length: 0)
            client.insertText("a\nb", replacementRange: unset)
            #expect(paste == ["a\nb"])
            client.setMarkedText(
                NSAttributedString(string: "kai"), selectedRange: NSRange(location: 3, length: 0),
                replacementRange: unset)
            try #require(window.makeFirstResponder(nil))
            #expect(!client.hasMarkedText())
            client.insertText("開", replacementRange: unset)
            #expect(input.isEmpty)
        }

        @Test
        func livePrismDiscardsPendingInputWhenTheChildExits() throws {
            let view = PrismTerminalView(frame: CGRect(x: 0, y: 0, width: 380, height: 160))
            let window = try focusedPrismWindow(for: view)
            defer { window.close() }
            var input = [[UInt8]]()
            view.onInput = { input.append($0) }
            let client = try #require(view.inputContext?.client)
            let unset = NSRange(location: NSNotFound, length: 0)
            #expect(client.validAttributesForMarkedText().isEmpty)
            #expect(client.characterIndex(for: .zero) == NSNotFound)
            #expect(client.attributedSubstring(forProposedRange: unset, actualRange: nil) == nil)
            client.setMarkedText("pre", selectedRange: unset, replacementRange: unset)
            view.show([[PrismViewCell(text: "$")]], cursor: (0, 0))
            #expect(client.hasMarkedText())
            client.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            view.onInput = nil
            #expect(!client.hasMarkedText())
            client.insertText("old", replacementRange: unset)
            #expect(input.isEmpty)
        }

        @Test
        func livePrismEscapeCancelsACompositionBeforeTyping() throws {
            let view = PrismTerminalView(frame: CGRect(x: 0, y: 0, width: 380, height: 160))
            let window = try focusedPrismWindow(for: view)
            defer { window.close() }
            var input = [[UInt8]]()
            view.onInput = { input.append($0) }
            let client = try #require(view.inputContext?.client)
            let unset = NSRange(location: NSNotFound, length: 0)
            client.setMarkedText("pre", selectedRange: unset, replacementRange: unset)
            let escape = try prismOption("\u{1b}", base: "\u{1b}", code: kVK_Escape, flags: [])
            view.keyDown(with: escape)
            #expect(!client.hasMarkedText())
            #expect(input.isEmpty)
            view.keyDown(with: escape)
            #expect(input == [[27]])
            try #require(window.makeFirstResponder(nil))
            view.keyDown(with: escape)
            #expect(input == [[27]])
        }

        private func prismOption(
            _ key: String, base: String, code: Int, flags: NSEvent.ModifierFlags
        ) throws -> NSEvent {
            try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                    windowNumber: 0, context: nil, characters: key,
                    charactersIgnoringModifiers: base, isARepeat: false, keyCode: UInt16(code)))
        }

        private func focusedPrismWindow(for view: PrismTerminalView) throws -> NSWindow {
            let window = NSWindow(
                contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view
            try #require(window.makeFirstResponder(view))
            try #require(window.firstResponder === view)
            return window
        }
    }
#endif
