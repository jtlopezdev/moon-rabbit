// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// TextKit can substitute an inactive fill when the window loses key status and
/// stop applying the selected ink when the terminal resigns first responder.
/// Keep both colors together without changing the stored text or its styles.
final class PrismSelectionLayout: NSLayoutManager {
    var selectionFill = NSColor.textColor
    private var selections = [NSValue]()

    func select(_ ranges: [NSValue], ink: NSColor) {
        // Temporary attributes invalidate drawing. Only update them on an actual change.
        guard ranges != selections else { return }
        clearSelection()
        selections = ranges
        for range in selections {
            addTemporaryAttribute(.foregroundColor, value: ink, forCharacterRange: range.rangeValue)
        }
    }

    func clearSelection() {
        for range in selections {
            removeTemporaryAttribute(.foregroundColor, forCharacterRange: range.rangeValue)
        }
        selections = []
    }

    override func drawBackground(forGlyphRange glyphs: NSRange, at origin: NSPoint) {
        super.drawBackground(forGlyphRange: glyphs, at: origin)
        guard !selections.isEmpty, let container = textContainers.first else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        selectionFill.setFill()
        for selection in selections {
            let selected = glyphRange(
                forCharacterRange: selection.rangeValue, actualCharacterRange: nil)
            let visible = NSIntersectionRange(glyphs, selected)
            guard visible.length > 0 else { continue }
            enumerateEnclosingRects(
                forGlyphRange: visible, withinSelectedGlyphRange: selected, in: container
            ) { rect, _ in
                rect.offsetBy(dx: origin.x, dy: origin.y).fill()
            }
        }
    }
}
