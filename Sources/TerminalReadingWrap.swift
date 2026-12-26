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

// Measure just the two ends of each candidate in the frozen reading.
// Reuse laid-out fragments, leaving long passages at their cited start.
extension KeptTextView {
    func completeVisibleContext(_ passages: [NSRange]) {
        guard !passages.isEmpty, let manager = textLayoutManager else { return }
        manager.textViewportLayoutController.layoutViewport()
        guard let visible = enclosingScrollView?.documentVisibleRect else { return }
        for range in passages {
            guard let span = passageBounds(range, in: manager), span.height <= visible.height
            else { continue }
            if span.minY < visible.minY || span.maxY > visible.maxY {
                scroll(NSPoint(x: visible.minX, y: span.midY - visible.height / 2))
            }
            return
        }
    }

    private func passageBounds(_ range: NSRange, in manager: NSTextLayoutManager) -> CGRect? {
        let start = manager.documentRange.location
        func fragment(at position: Int) -> CGRect? {
            guard let location = manager.location(start, offsetBy: position),
                let fragment = manager.textLayoutFragment(for: location),
                fragment.state == .layoutAvailable
            else { return nil }
            return fragment.layoutFragmentFrame
        }
        guard let first = fragment(at: range.location),
            let last = fragment(at: NSMaxRange(range) - 1)
        else { return nil }
        return first.union(last).offsetBy(dx: 0, dy: textContainerOrigin.y)
    }
}
