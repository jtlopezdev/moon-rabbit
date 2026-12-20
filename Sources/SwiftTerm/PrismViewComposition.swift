// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG || MOON_RABBIT_EXPERIMENTAL
    import AppKit
    import Carbon.HIToolbox

    // An input method can replace its own unfinished string. It never edits
    // the terminal document, even if a selection happens to be active.
    @MainActor
    final class PrismViewComposition: NSView, @MainActor NSTextInputClient {
        // A delayed selection notification asks for the current window and
        // walks the responder chain, even when input has already ended.
        private var view: PrismTerminalView? { superview as? PrismTerminalView }
        lazy var context = NSTextInputContext(client: self)
        private var marked = ""
        private var selection = NSRange(location: 0, length: 0)
        private var command = false

        private var focused: PrismTerminalView? {
            guard let view, view.window?.firstResponder === view, view.onInput != nil else {
                return nil
            }
            return view
        }

        func consume(_ event: NSEvent) -> Bool {
            guard focused != nil else { return false }
            if event.keyCode == UInt16(kVK_Escape), hasMarkedText() {
                cancel()
                return true
            }
            command = false
            return context.handleEvent(event) && (!command || hasMarkedText())
        }

        func cancel() {
            unmarkText()
            context.discardMarkedText()
        }

        func draw(at point: CGPoint, font: NSFont, theme: TerminalTheme) {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: theme.foregroundColor,
                .backgroundColor: theme.backgroundColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
            ]
            (marked as NSString).draw(at: point, withAttributes: attributes)
        }

        private func plain(_ value: Any) -> String {
            (value as? NSAttributedString)?.string ?? (value as? String) ?? ""
        }

        func insertText(_ string: Any, replacementRange: NSRange) {
            let text = plain(string)
            unmarkText()
            guard let focused, !text.isEmpty else { return }
            if text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) {
                focused.onPaste?(text)
            } else {
                focused.onInput?(Array(text.utf8))
            }
        }

        func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
            guard let focused else { return }
            marked = plain(string)
            selection = clipped(selectedRange)
            focused.needsDisplay = true
        }

        private func clipped(_ range: NSRange) -> NSRange {
            let end = marked.utf16.count
            let start = min(max(range.location, 0), end)
            return NSRange(location: start, length: min(max(range.length, 0), end - start))
        }

        func unmarkText() {
            marked = ""
            selection = NSRange(location: 0, length: 0)
            view?.needsDisplay = true
        }

        func hasMarkedText() -> Bool { !marked.isEmpty }
        func markedRange() -> NSRange {
            NSRange(location: hasMarkedText() ? 0 : NSNotFound, length: marked.utf16.count)
        }
        func selectedRange() -> NSRange { selection }
        override func doCommand(by selector: Selector) { command = true }
        func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }

        func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?)
            -> NSAttributedString?
        {
            let clipped = clipped(range)
            guard clipped.length > 0 else { return nil }
            actualRange?.pointee = clipped
            return NSAttributedString(string: (marked as NSString).substring(with: clipped))
        }

        func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
            guard let view, let window = view.window else { return .zero }
            actualRange?.pointee = markedRange()
            return window.convertToScreen(view.convert(view.cursorRect, to: nil))
        }

        // macOS 26 asks the input client for both screen rectangles during a
        // selection update. The attached terminal owns the visible document.
        var documentVisibleRect: NSRect {
            guard let view, let window else { return .zero }
            return window.convertToScreen(view.convert(view.visibleRect, to: nil))
        }

        var unionRectInVisibleSelectedRange: NSRect {
            guard let view, let window else { return .zero }
            if !hasMarkedText(), view.selectedRanges.contains(where: { $0.rangeValue.length > 0 }),
                let selected = (view as any NSTextInputClient).unionRectInVisibleSelectedRange
            {
                return selected
            }
            var caret = view.cursorRect
            caret.size.width = 0
            return window.convertToScreen(view.convert(caret, to: nil))
        }

        func characterIndex(for point: NSPoint) -> Int { NSNotFound }
    }
#endif
