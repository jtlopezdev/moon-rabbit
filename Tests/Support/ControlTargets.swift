// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

extension TerminalWindowTests {
    func expectSearchTargets(in field: NSSearchField) throws {
        let cell = try #require(field.cell as? NSSearchFieldCell)
        try #require(!field.stringValue.isEmpty)
        let search = cell.searchButtonRect(forBounds: field.bounds)
        let cancel = cell.cancelButtonRect(forBounds: field.bounds)
        let text = cell.searchTextRect(forBounds: field.bounds)
        #expect(field.controlSize == NSSearchField().controlSize)
        #expect(field.bounds.height >= 24 && text.width >= 24)
        #expect(field.bounds.contains(text))
        #expect(field.visibleRect.contains(field.bounds))
        try expectHit(in: field, at: NSPoint(x: text.midX, y: text.midY))
        // The pane filter's magnifying glass is decorative. Find opens an options menu.
        let buttons = field.searchMenuTemplate == nil ? [cancel] : [search, cancel]
        for button in buttons {
            #expect(button.width >= 24 && button.height >= 24)
            try expectHit(in: field, at: NSPoint(x: button.midX, y: button.midY))
            try expectHit(in: field, at: NSPoint(x: button.maxX - 5, y: button.midY))
        }
    }

    func expectOverlayTarget(in terminal: NSView) throws {
        let scroller = try #require(terminal.subviews.compactMap { $0 as? NSScroller }.first)
        try #require(!scroller.isHidden && !scroller.bounds.isEmpty)
        let center = NSPoint(x: scroller.bounds.midX, y: scroller.bounds.midY)
        try expectHit(in: scroller, at: center)
    }

    func expectRowTarget(_ row: Int, in table: NSTableView) throws {
        let frame = table.rect(ofRow: row)
        // Sample the corners just inside a 24-point target in the middle of the row.
        for xOffset in [-11.5, 11.5] {
            for yOffset in [-11.5, 11.5] {
                let point = NSPoint(x: frame.midX + xOffset, y: frame.midY + yOffset)
                #expect(table.row(at: point) == row)
                try expectHit(in: table, at: point)
            }
        }
    }

    private func expectHit(in view: NSView, at point: NSPoint) throws {
        let content = try #require(view.window?.contentView)
        let location = view.convert(point, to: content.superview)
        let hit = try #require(content.hitTest(location))
        #expect(
            hit === view || hit.isDescendant(of: view),
            "\(type(of: view)) at \(NSStringFromPoint(point)) hit \(type(of: hit))")
    }
}
