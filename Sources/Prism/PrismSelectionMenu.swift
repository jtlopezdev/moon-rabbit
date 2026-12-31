// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension PrismTerminalView: TerminalHistorySelecting {
    var selectedPassages: [TerminalSelectionSpan] {
        guard selectionDrag != .cancelled else { return [] }
        return historySelections.map {
            TerminalSelectionSpan(
                firstRow: $0.first.row, firstOffset: $0.first.offset,
                lastRow: $0.last.row, lastOffset: $0.last.offset)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        // NSTextView can select a word while preparing its menu. Only offer
        // sharing for an existing selection that the user actually clicked.
        guard let window, event.window === window, window.firstResponder === self,
            let controller = window.windowController as? TerminalWindowController,
            let application = controller.draftPairing?.application
        else { return super.menu(for: event) }
        let selection = selectionCoordinates
        let selected = clickedSelection(event, ranges: selection.visible)
        var items = selected ? TerminalSelectionMenu(application, for: self)?.items() ?? [] : []
        if let item = TerminalDraftMenu.contextualItem(controller.draftPairing) {
            items.append(item)
        }
        let standard = super.menu(for: event)
        guard !items.isEmpty, !selected || selectionCoordinates == selection,
            window.firstResponder === self
        else {
            return standard
        }
        // Never install pane-specific actions on a shared AppKit menu.
        let menu = standard?.copy() as? NSMenu ?? NSMenu()
        if !menu.items.isEmpty { menu.insertItem(.separator(), at: 0) }
        for item in items.reversed() { menu.insertItem(item, at: 0) }
        return menu
    }

    private func clickedSelection(_ event: NSEvent, ranges: [NSValue]) -> Bool {
        guard ranges.contains(where: { $0.rangeValue.length > 0 }),
            let layoutManager, let textContainer
        else { return false }
        let point = convert(event.locationInWindow, from: nil)
        let local = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        // An insertion point would miss the trailing half of the last character.
        let index = layoutManager.characterIndex(
            for: local, in: textContainer, fractionOfDistanceBetweenInsertionPoints: nil)
        guard ranges.contains(where: { NSLocationInRange(index, $0.rangeValue) }) else {
            return false
        }
        // TextKit returns the nearest glyph even outside the rendered line.
        let glyph = layoutManager.glyphIndex(for: local, in: textContainer)
        guard glyph < layoutManager.numberOfGlyphs else { return false }
        let range = NSRange(location: glyph, length: 1)
        return layoutManager.boundingRect(forGlyphRange: range, in: textContainer).contains(local)
    }
}
