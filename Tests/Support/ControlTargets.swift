// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

@MainActor
func firstSubview<View: NSView>(_ type: View.Type, in view: NSView) -> View? {
    if let candidate = view as? View { return candidate }
    return view.subviews.lazy.compactMap { firstSubview(type, in: $0) }.first
}

@MainActor
func textValues(in view: NSView) -> [String] {
    let own = (view as? NSTextField)?.stringValue ?? (view as? NSTextView)?.string
    return [own].compactMap { $0 } + view.subviews.flatMap(textValues)
}

@MainActor
func alertButton(_ title: String, in view: NSView) -> NSButton? {
    if let button = view as? NSButton, button.title == title { return button }
    return view.subviews.lazy.compactMap { alertButton(title, in: $0) }.first
}

extension TerminalWindowTests {
    func expectSearchTargets(in field: NSSearchField) throws {
        let cell = try #require(field.cell as? NSSearchFieldCell)
        try #require(!field.stringValue.isEmpty)
        let text = cell.searchTextRect(forBounds: field.bounds)
        #expect(field.bounds.height >= 24 && text.width >= 24)
        #expect(field.bounds.contains(text))
        #expect(field.visibleRect.contains(field.bounds))
        try expectHit(in: field, at: NSPoint(x: text.midX, y: text.midY))
        // WCAG2ICT 2.5.8 allows unmodified platform targets. Compare to a
        // full-width field at AppKit's default size on this OS.
        let standard = NSSearchField()
        standard.searchMenuTemplate = field.searchMenuTemplate
        standard.stringValue = "q"
        standard.setFrameSize(NSSize(width: 320, height: standard.intrinsicContentSize.height))
        #expect(field.controlSize == standard.controlSize)
        for (button, expected) in try zip(buttonTargets(in: field), buttonTargets(in: standard)) {
            try #require(!button.isEmpty)
            #expect(button.size == expected.size)
            try expectHit(in: field, at: NSPoint(x: button.midX, y: button.midY))
            try expectHit(in: field, at: NSPoint(x: button.maxX - 5, y: button.midY))
        }
    }

    private func buttonTargets(in field: NSSearchField) throws -> [NSRect] {
        let cell = try #require(field.cell as? NSSearchFieldCell)
        let cancel = cell.cancelButtonRect(forBounds: field.bounds)
        // The pane filter's magnifying glass is decorative. Find opens an options menu.
        let options = cell.searchButtonRect(forBounds: field.bounds)
        let buttons = field.searchMenuTemplate == nil ? [cancel] : [options, cancel]
        // AppKit can place a button half a point beyond the field's edge.
        return buttons.map { $0.intersection(field.bounds) }
    }

    func expectOverlayTarget(in terminal: NSView) throws {
        let scroller = try #require(terminal.subviews.compactMap { $0 as? NSScroller }.first)
        try #require(!scroller.isHidden && !scroller.bounds.isEmpty)
        let center = NSPoint(x: scroller.bounds.midX, y: scroller.bounds.midY)
        try expectHit(in: scroller, at: center)
    }

    func expectRowTarget(_ row: Int, in table: NSTableView) throws {
        for point in targetSamples(in: table.rect(ofRow: row)) {
            #expect(table.row(at: point) == row)
            try expectHit(in: table, at: point)
        }
    }
}

@MainActor
func expectButtonTarget(_ button: NSButton) throws {
    let window = try #require(button.window)
    let cell = try #require(button.cell)
    let bounds = button.bounds
    let target = NSRect(x: bounds.midX - 12, y: bounds.midY - 12, width: 24, height: 24)
    #expect(button.visibleRect.contains(target), "\(button.title) \(button.visibleRect)")
    for point in targetSamples(in: bounds) {
        try expectHit(in: button, at: point)
        let event = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseDown, location: button.convert(point, to: nil),
                modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                clickCount: 1, pressure: 1))
        let hit = cell.hitTest(for: event, in: bounds, of: button)
        #expect(hit.contains(.trackableArea), "\(button.title) at \(point) \(bounds)")
    }
}

@MainActor
private func targetSamples(in frame: NSRect) -> [NSPoint] {
    // Center and corners half a point inside the 24-point target.
    let offsets: [CGFloat] = [-11.5, 11.5]
    return [NSPoint(x: frame.midX, y: frame.midY)]
        + offsets.flatMap { x in
            offsets.map { y in NSPoint(x: frame.midX + x, y: frame.midY + y) }
        }
}

@MainActor
private func expectHit(in view: NSView, at point: NSPoint) throws {
    let content = try #require(view.window?.contentView)
    let location = view.convert(point, to: content.superview)
    let hit = try #require(content.hitTest(location))
    #expect(
        hit === view || hit.isDescendant(of: view),
        "\(type(of: view)) at \(NSStringFromPoint(point)) hit \(type(of: hit))")
}
