// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@MainActor
func visibleText(_ string: String, in text: NSTextView) throws -> NSRect {
    let range = (text.string as NSString).range(of: string)
    try #require(range.location != NSNotFound)
    return try assertVisibleGlyphs(range, in: text)
}

@MainActor
@discardableResult
func assertVisibleGlyphs(_ range: NSRange, in text: NSTextView) throws -> NSRect {
    try #require(range.location != NSNotFound && range.length > 0)
    let window = try #require(text.window)
    var visible = NSRect.null
    for index in [range.location, NSMaxRange(range) - 1] {
        let glyph = NSRange(location: index, length: 1)
        let rect: NSRect
        if text.enclosingScrollView != nil {
            rect = try text.fullGlyph(at: index)
        } else {
            let screen = text.firstRect(forCharacterRange: glyph, actualRange: nil)
            rect = text.convert(window.convertFromScreen(screen), from: nil)
        }
        try #require(!rect.isEmpty)
        let clip = text.enclosingScrollView?.documentVisibleRect ?? text.bounds
        let frame = clip.intersection(text.visibleRect)
        #expect(frame.contains(rect), "Glyph \(index) at \(rect), viewport \(frame)")
        visible = visible.union(rect)
    }
    return visible
}

extension NSTextView {
    // A text input client's candidate rectangle can already be clipped.
    // Ask TextKit for the full typographic segment in document coordinates.
    func fullGlyph(at offset: Int) throws -> CGRect {
        let manager = try #require(textLayoutManager)
        let start = manager.documentRange.location
        let first = try #require(manager.location(start, offsetBy: offset))
        let end = try #require(manager.location(first, offsetBy: 1))
        let range = try #require(NSTextRange(location: first, end: end))
        var rect = CGRect.null
        manager.enumerateTextSegments(in: range, type: .standard, options: [.rangeNotRequired]) {
            _, frame, _, _ in
            rect = rect.union(frame)
            return true
        }
        try #require(!rect.isEmpty)
        return rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }
}
