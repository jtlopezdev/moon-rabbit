// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalReading {
    func makeReadingOptions() -> NSStackView {
        NSStackView(views: [status, NSView(), makeWrapButton()])
    }

    func makeWrapButton() -> NSButton {
        let wrap = SharingButton(
            checkboxWithTitle: "Wrap lines", target: self, action: #selector(wrapLines))
        wrap.keyEquivalent = "l"
        wrap.keyEquivalentModifierMask = [.command, .option]
        wrap.toolTip = "Wrap lines (⌥⌘L)"
        wrap.state = .on
        return wrap
    }

    @objc private func wrapLines(_ sender: NSButton) {
        guard let scroll = textView.enclosingScrollView, let container = textView.textContainer
        else { return }
        let anchor = readingAnchor()
        let wrap = sender.state == .on
        scroll.hasHorizontalScroller = !wrap
        textView.autoresizingMask = wrap ? .width : []
        textView.isHorizontallyResizable = !wrap
        container.widthTracksTextView = wrap
        if wrap {
            textView.setFrameSize(
                NSSize(width: scroll.contentSize.width, height: textView.frame.height))
        } else {
            // AppKit can cap a resizable text view at the window's original width.
            textView.maxSize.width = .greatestFiniteMagnitude
            container.size.width = textView.maxSize.width
        }
        reveal(anchor)
    }

    private func readingAnchor() -> NSRange {
        // A retained selection can be many pages away from the current reading position.
        if hasTextSelection, let hostWindow {
            let range = textView.selectedRange()
            let bounds = textView.firstRect(forCharacterRange: range, actualRange: nil)
            let match = textView.convert(hostWindow.convertFromScreen(bounds), from: nil)
            if match.intersects(textView.visibleRect) { return range }
        }
        // A point inside the top inset can resolve to the end of the document.
        // Sample just inside the line so fractional bounds don't pick the previous row.
        let visible = textView.visibleRect
        let point = NSPoint(
            x: max(visible.minX, textView.textContainerInset.width),
            y: max(visible.minY + 1, textView.textContainerInset.height))
        return NSRange(location: textView.characterIndexForInsertion(at: point), length: 0)
    }

    private func reveal(_ anchor: NSRange) {
        textView.scrollRangeToVisible(anchor)
        // A minimal reveal can leave the top line at the bottom of the viewport.
        // Realign it to avoid walking up the document on successive toggles.
        guard anchor.length == 0, anchor.location > 0 else { return }
        let caret = textView.firstRect(forCharacterRange: anchor, actualRange: nil)
        guard caret.height > 0, let hostWindow else { return }
        let line = textView.convert(hostWindow.convertFromScreen(caret), from: nil)
        textView.scroll(NSPoint(x: textView.visibleRect.minX, y: line.minY))
    }
}

// TextKit can split the spare space above and below a citation between
// two incomplete paragraphs. Inspect just those two layout fragments.
extension KeptTextView {
    func completeVisibleContext(around selection: NSRange) {
        guard selection.length > 0, let manager = textLayoutManager,
            let visible = enclosingScrollView?.documentVisibleRect
        else { return }
        let rect = visible.offsetBy(dx: -textContainerOrigin.x, dy: -textContainerOrigin.y)
        let start = manager.documentRange.location
        guard let first = manager.textLayoutFragment(for: CGPoint(x: rect.midX, y: rect.minY + 1)),
            let last = manager.textLayoutFragment(for: CGPoint(x: rect.midX, y: rect.maxY - 1)),
            first.state == .layoutAvailable, last.state == .layoutAvailable,
            manager.offset(from: start, to: first.rangeInElement.endLocation) <= selection.location,
            manager.offset(from: start, to: last.rangeInElement.location) >= NSMaxRange(selection),
            let top = DraftPaneLayout.readingTop(
                visible: rect, first: first.layoutFragmentFrame, last: last.layoutFragmentFrame)
        else { return }
        scroll(NSPoint(x: visible.minX, y: top + textContainerOrigin.y))
    }
}
