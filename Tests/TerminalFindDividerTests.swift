// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [SplitDirection.right, .below], [true, false])
    func findRemainsVisibleAsTheDividerMoves(direction: SplitDirection, primary: Bool) throws {
        let app = AppFixture(splitFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.terminalWindow)
        try app.splitPane(direction, in: controller)
        if primary { try app.pressFocusPaneShortcut(in: window) }
        let pane = controller.terminal
        let split = try #require(pane.superview?.superview as? NSSplitView)
        let divider = try #require(
            split.accessibilitySplitters()?.first as? any NSAccessibilityProtocol)
        try #require(divider.accessibilityRole() == .splitter)
        let size = direction.extent(in: split.bounds.size) - split.dividerThickness
        let initial = direction.extent(in: pane.bounds.size)
        try expectFindAtLimit(in: pane, app: app) {
            divider.setAccessibilityValue(NSNumber(value: primary ? 36 : size - 36))
        }
        #expect(direction.extent(in: pane.bounds.size) < initial)
        let editor = try #require(window.firstResponder as? NSTextView)
        window.setFrame(NSRect(origin: window.frame.origin, size: window.minSize), display: true)
        #expect(window.frame.size == window.minSize)
        try expectInvalidFindVisible(in: pane, editor: editor)
        #expect(split.visibleRect.contains(split.bounds))
        #expect(controller.terminal === pane)
    }
}
