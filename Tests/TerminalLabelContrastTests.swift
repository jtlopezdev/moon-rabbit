// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test
    func feedbackRetainsContrastForInvalidPatternsAndNoMatches() throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let terminal = try #require(app.delegate.controllers.first?.terminal)
        let field = try openFindField(in: terminal, app: app)
        let editor = try #require(field.currentEditor() as? NSTextView)
        let bar = try activeFindBar(in: terminal)
        try chooseFindItem("Regular Expression", in: field)
        for (query, expected) in [("[", invalidPatternMessage), ("missing", "No matches")] {
            try replaceFindQuery(query, in: field)
            try app.type("\r", keyCode: UInt16(kVK_Return), in: editor)
            bar.window?.contentView?.layoutSubtreeIfNeeded()
            let feedback = try #require(visibleFindFeedback(in: bar).first)
            try #require(feedback.stringValue == expected)
            try expectFeedbackContrast(feedback)
        }
    }

    func expectFeedbackContrast(_ label: NSTextField, in bar: TerminalFindControls? = nil) throws {
        let window = try #require(label.window)
        let original = window.appearance
        defer { window.appearance = original }
        let appearances: [NSAppearance.Name] = [.aqua, .darkAqua]
        for name in appearances {
            let requested = try #require(NSAppearance(named: name))
            window.appearance = requested
            window.contentView?.layoutSubtreeIfNeeded()
            try #require(label.effectiveAppearance.bestMatch(from: appearances) == name)
            try expectVisibleInk(label, in: name)
            if let bar { try expectFeedbackBacking(label, in: bar) }
        }
    }

    private func expectFeedbackBacking(_ label: NSTextField, in bar: TerminalFindControls) throws {
        // Include the extra point around the cell seen in the native accessibility audit.
        let rect = label.convert(label.bounds, to: bar).insetBy(dx: -1, dy: -1)
        try #require(bar.bounds.contains(rect))
        let pixels = try #require(bar.bitmapImageRepForCachingDisplay(in: rect))
        bar.cacheDisplay(in: rect, to: pixels)
        let center = pixels.pixelsWide / 2
        let fill = try #require(pixels.colorAt(x: pixels.pixelsWide - 6, y: pixels.pixelsHigh / 2))
        for edge in [0, pixels.pixelsHigh - 1] {
            let backing = try #require(pixels.colorAt(x: center, y: edge))
            #expect(backing.alphaComponent == 1)
            #expect(backing == fill)
        }
    }

    private func expectVisibleInk(_ label: NSTextField, in name: NSAppearance.Name) throws {
        try #require(!label.isHiddenOrHasHiddenAncestor && !label.visibleRect.isEmpty)
        // Cached drawings omit opacity applied when compositing ancestors.
        let views = sequence(first: label as NSView, next: \.superview)
        try #require(views.allSatisfy { $0.alphaValue == 1 })
        let ink = try checkedInk(label, appearance: label.effectiveAppearance)
        let pixels = try #require(label.bitmapImageRepForCachingDisplay(in: label.bounds))
        label.cacheDisplay(in: label.bounds, to: pixels)
        let corner = try #require(pixels.colorAt(x: 0, y: 0))
        try #require(corner.alphaComponent == 1, "Translucent label in \(name)")
        let background = try contrastColor(corner)
        #expect(ink.ratio(against: background) >= TerminalContrast.textMinimum)
        let ratios = try glyphContrasts(
            in: pixels, columns: 0..<pixels.pixelsWide, against: background)
        // Require visible strokes without treating antialiased edges as solid ink.
        let strokes = ratios.filter { $0 >= TerminalContrast.textMinimum }
        #expect(strokes.count * 100 >= ratios.count, "Missing or faint text in \(name)")
    }

    private func checkedInk(_ label: NSTextField, appearance: NSAppearance) throws
        -> TerminalContrast
    {
        let foreground = try #require(label.textColor)
        let background = try #require(label.backgroundColor)
        let pixels = try bitmap(width: 2, height: 1) {
            appearance.performAsCurrentDrawingAppearance {
                background.setFill()
                NSRect(x: 0, y: 0, width: 2, height: 1).fill()
                foreground.setFill()
                NSRect(x: 1, y: 0, width: 1, height: 1).fill(using: .sourceOver)
            }
        }
        let fill = try contrastColor(#require(pixels.colorAt(x: 0, y: 0)))
        let ink = try contrastColor(#require(pixels.colorAt(x: 1, y: 0)))
        #expect(ink.ratio(against: fill) >= TerminalContrast.textMinimum)
        return ink
    }
}
