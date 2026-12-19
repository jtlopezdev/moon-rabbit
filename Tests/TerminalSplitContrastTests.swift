// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(
        arguments: [
            NSAppearance.Name.aqua, .darkAqua, .accessibilityHighContrastAqua,
            .accessibilityHighContrastDarkAqua,
        ], [SplitDirection.right, .below])
    func splitFocusRemainsVisibleOnProgramBackgrounds(
        name: NSAppearance.Name, direction: SplitDirection
    ) async throws {
        let appearance = try #require(NSAppearance(named: name))
        let dark = name == .darkAqua || name == .accessibilityHighContrastDarkAqua
        let app = AppFixture(shellFixture(splitColorScript(dark: dark)))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        window.appearance = appearance
        let first = controller.terminal
        if direction == .right {
            _ = try app.splitRight(in: controller)
        } else {
            try app.press("D", keyCode: 2, in: window, modifiers: [.command, .shift])
        }
        let second = controller.terminal
        try #require(first !== second)
        try #require(controller.terminalWindow?.splitDirection == direction)
        for pane in [second, first] {
            if pane === first { try app.pressFocusPaneShortcut(in: window) }
            try #require(controller.terminal === pane && window.firstResponder === pane)
            try await checkSplitBackgrounds(
                in: controller, appearance: appearance, first: pane === first)
        }
    }

    @Test
    func focusEdgeSurvivesRoundingOfADeepColorBackground() async throws {
        let app = AppFixture(shellFixture("IFS= read -r line"))
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let appearance = try #require(NSAppearance(named: .darkAqua))
        window.appearance = appearance
        let pane = try app.splitRight(in: controller)
        let split = try #require(pane.superview?.superview as? NSSplitView)
        // The gold accent clears 3:1 at 16 bits but falls below it over the rounded #887878.
        pane.feed(text: "\u{1b}]11;#881178017801\u{7}")
        let expected = NSColor(
            srgbRed: 0x8811 / 65535, green: 0x7801 / 65535, blue: 0x7801 / 65535, alpha: 1)
        try await waitFor("the 16-bit OSC 11 background") {
            appearanceMatches(appearance, in: controller, background: expected)
        }
        _ = try checkFocusEdge(split, first: false)
    }

    @Test
    func onlyChangedActiveBackgroundsInvalidateTheDivider() throws {
        let sessions = CompositionSessions()
        let plan = ShellLaunchPlan.login(shell: "/bin/sh", homeDirectory: "/private/tmp")
        let app = AppFixture(plan, makeSession: sessions.make)
        defer { app.close() }
        let window = try #require(app.delegate.controllers.first?.window)
        let left = try #require(sessions.created.first)
        try app.press("d", keyCode: 2, in: window)
        let right = try #require(sessions.created.last)
        try #require(window.firstResponder === right.view)
        let split = try #require(right.view.superview?.superview as? NSSplitView)
        let layer = try #require(split.layer)
        window.display()
        layer.displayIfNeeded()
        try #require(!layer.needsDisplay())
        left.changeBackground(to: .black)
        #expect(!layer.needsDisplay())
        right.changeBackground(to: .red)
        #expect(window.backgroundColor == .red)
        #expect(layer.needsDisplay())
        window.display()
        layer.displayIfNeeded()
        try #require(!layer.needsDisplay())
        right.changeBackground(to: .red)
        #expect(!layer.needsDisplay())
    }

    private func splitColorScript(dark: Bool) -> String {
        let colors = TerminalTheme.moonRabbit.palette.accent
        let accent = String(format: "#%06X", dark ? colors.dark : colors.light)
        return #"""
            IFS= read -r line || exit
            printf '\033]11;\#(accent)\007'
            IFS= read -r line || exit
            printf '\033]111\007'
            IFS= read -r line
            """#
    }

    private func checkSplitBackgrounds(
        in controller: TerminalWindowController, appearance: NSAppearance, first: Bool
    ) async throws {
        let pane = controller.terminal
        let split = try #require(pane.superview?.superview as? NSSplitView)
        try await waitFor("the default background") {
            appearanceMatches(appearance, in: controller)
        }
        let original = try checkFocusEdge(split, first: first)
        let selection = try checkSelection(in: pane)
        pane.send(txt: "change\n")
        try await waitFor("OSC 11 to match the focus accent") {
            appearanceMatches(
                appearance, in: controller, background: TerminalTheme.moonRabbit.accentColor)
        }
        let window = try #require(controller.window)
        try expectTitlebarBackground(.moonRabbit, in: window)
        _ = try checkFocusEdge(split, first: first)
        #expect(try checkSelection(in: pane) != selection)
        pane.send(txt: "reset\n")
        try await waitFor("OSC 111 to restore the theme") {
            appearanceMatches(appearance, in: controller)
        }
        try expectTitlebarBackground(.moonRabbit, in: window)
        #expect(try checkFocusEdge(split, first: first) == original)
        #expect(try checkSelection(in: pane) == selection)
    }

    private func checkSelection(in pane: LocalProcessTerminalView) throws -> NSColor {
        var fill: NSColor?
        var text: NSColor?
        pane.effectiveAppearance.performAsCurrentDrawingAppearance {
            fill = pane.selectedTextBackgroundColor.usingColorSpace(.sRGB)
            text = pane.selectedTextForegroundColor.usingColorSpace(.sRGB)
        }
        let color = try #require(fill)
        let highlight = try contrastColor(color)
        let backing = try contrastColor(pane.effectiveBackgroundColor)
        let glyph = try contrastColor(#require(text))
        #expect(highlight.ratio(against: backing) >= TerminalContrast.nonTextMinimum)
        #expect(glyph.ratio(against: highlight) >= TerminalContrast.textMinimum)
        return color
    }

    @discardableResult
    func checkFocusEdge(_ split: NSSplitView, first: Bool) throws -> NSColor {
        let window = try #require(split.window)
        let start = try #require(split.arrangedSubviews.first?.frame)
        let end = try #require(split.arrangedSubviews.last?.frame)
        let width = split.dividerThickness
        let rect =
            split.isVertical
            ? NSRect(x: start.maxX, y: 0, width: width, height: 64)
            : NSRect(x: 0, y: min(start.maxY, end.maxY), width: 64, height: width)
        let image = try renderDivider(split, in: rect, over: window.backgroundColor)
        func pixel(_ distance: Int, _ row: Int) throws -> NSColor {
            // Bitmap rows run from the top, independent of the split view's coordinates.
            let y = split.isFlipped ? Int(width) - 1 - distance : distance
            return try #require(
                image.colorAt(x: split.isVertical ? distance : row, y: split.isVertical ? row : y))
        }
        let last = Int(width) - 1
        let edge = try pixel(first ? 0 : last, 2)
        let backing = try pixel(last / 2, 2)
        // All three points of the marker must be visible, with a clear center and opposite edge.
        for offset in 0...last {
            let distance = first ? offset : last - offset
            #expect(try pixel(distance, 2) == (offset < 3 ? edge : backing))
        }
        try checkDirection(first: first, edge: edge, backing: backing, pixel: pixel)
        let ratio = try contrastColor(edge).ratio(against: contrastColor(backing))
        #expect(ratio >= TerminalContrast.nonTextMinimum, "Focus on first pane \(first)")
        return edge
    }

    // With equal pane backgrounds, the stripe alone can look like the entire divider.
    // The centered triangle should taper toward the focused pane, even without color.
    private func checkDirection(
        first: Bool, edge: NSColor, backing: NSColor, pixel: (Int, Int) throws -> NSColor
    ) throws {
        let near = first ? 2 : 7
        let far = first ? 7 : 2
        for distance in [near, far] {
            #expect(try pixel(distance, 32) == edge)
            #expect(try pixel(distance, 23) == backing)
        }
        for row in [28, 35] {
            #expect(try pixel(near, row) == backing)
            #expect(try pixel(far, row) == edge)
        }
    }

    func renderDivider(_ split: NSSplitView, in rect: NSRect, over backing: NSColor? = nil) throws
        -> NSBitmapImageRep
    {
        try bitmap(width: Int(rect.width), height: Int(rect.height)) {
            split.effectiveAppearance.performAsCurrentDrawingAppearance {
                NSGraphicsContext.current?.cgContext.translateBy(x: -rect.minX, y: -rect.minY)
                if let backing {
                    backing.setFill()
                    rect.fill()
                }
                split.drawDivider(in: rect)
            }
        }
    }
}
