// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func sharingPreviewRetainsContrast() throws {
        let source = "The quick brown fox jumps over 1234"
        let fixture = KeptTextFixture(sharing: source)
        defer { fixture.close() }
        let reader = fixture.window
        let draft = try #require(reader.reading.sharing)
        draft.question.stringValue = "Why does the test fail?"
        let content = try #require(reader.contentView)
        let button = try #require(alertButton("Copy for Agent", in: content))
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = try #require(NSAppearance(named: name))
            reader.appearance = appearance
            content.layoutSubtreeIfNeeded()
            content.displayIfNeeded()
            let line = NSRect(x: 0, y: 0, width: reader.reading.textView.bounds.width, height: 35)
            try checkSharedInk(reader.reading.textView.convert(line, to: content), in: content)
            try checkSharedInk(
                draft.question.convert(draft.question.bounds, to: content), in: content)
            try checkSharedInk(button.convert(button.bounds, to: content), in: content)
        }
    }

    @Test
    func sharingLiveSelectionRetainsContrast() async throws {
        let sample = "   Selected output stays legible"
        let fixture = SelectionFixture(plan: shellFixture("printf '\(sample)'; IFS= read -r end"))
        defer { fixture.close() }
        let session = try await fixture.ready(sample)
        let view = session.terminal
        let reader = try fixture.open("Ask About Selection…")
        let window = try #require(reader.hostWindow)
        let content = try #require(window.contentView)
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            window.appearance = NSAppearance(named: name)
            content.layoutSubtreeIfNeeded()
            content.displayIfNeeded()
            try #require(view.selectedRange().length == sample.utf16.count)
            let screen = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
            let rect = content.convert(window.convertFromScreen(screen), from: nil)
            try checkSharedInk(rect, in: content)
        }
    }

    func expectCheckedLineContrast(_ label: NSTextField) throws {
        let window = try #require(label.window)
        let content = try #require(window.contentView)
        let original = window.appearance
        defer { window.appearance = original }
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            window.appearance = NSAppearance(named: name)
            content.layoutSubtreeIfNeeded()
            try #require(label.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == name)
            try expectVisibleInk(label, in: name)
            try #require(label.visibleRect.width >= label.intrinsicContentSize.width)
            // Include the actual backing where the label ends on a half point.
            let bounds = label.convert(label.bounds, to: content).integral
            for scale in [1, 2] {
                let pixels = try bitmap(
                    width: Int(bounds.width) * scale, height: Int(bounds.height) * scale
                ) {}
                pixels.size = bounds.size
                content.cacheDisplay(in: bounds, to: pixels)
                let image = try #require(pixels.cgImage)
                let sample = try #require(
                    SheetTextContrast(image, text: label.stringValue), "\(name) \(scale)×")
                #expect(sample.passes, "\(name) \(scale)× contrast \(sample.minimumRatio)")
            }
        }
    }

    func checkSharedInk(_ area: NSRect, in content: NSView) throws {
        // Draw the actual control over its parent surface. Sample the backing
        // inside the left inset, clear of both the title and the rounded edge.
        let pixels = try #require(content.bitmapImageRepForCachingDisplay(in: area))
        content.cacheDisplay(in: area, to: pixels)
        let pixel = try #require(pixels.colorAt(x: 1, y: pixels.pixelsHigh / 2))
        try #require(pixel.alphaComponent == 1)
        let background = try contrastColor(pixel)
        let columns = 10..<(pixels.pixelsWide - 10)
        let ratios = try glyphContrasts(in: pixels, columns: columns, against: background)
        let strokes = ratios.count { $0 >= TerminalContrast.textMinimum }
        #expect(strokes * 100 >= ratios.count, "Missing or faint text in \(area)")
    }
}
