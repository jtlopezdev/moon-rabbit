// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit
@testable import SwiftTerm

extension TerminalWindowTests {
    @Test(arguments: [SplitDirection.right, .below], [NSScroller.Style.legacy, .overlay])
    func windowMenuResizesEitherPaneWithoutDragging(
        _ direction: SplitDirection, style: NSScroller.Style
    ) async throws {
        let app = AppFixture(splitFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.terminalWindow)
        let menu = try #require(app.application.mainMenu?.item(withTitle: "Window")?.submenu)
        let grow = try #require(menu.item(withTitle: "Grow Pane"))
        let shrink = try #require(menu.item(withTitle: "Shrink Pane"))
        menu.update()
        #expect(!grow.isEnabled && !shrink.isEnabled)
        let first = controller.terminal
        try app.splitPane(direction, in: controller)
        let second = controller.terminal
        try #require(window.splitDirection == direction && second !== first)
        for pane in [first, second] {
            // A preferred scroller change can consume two columns without moving the divider.
            let view = try #require(pane as? SystemAppearanceTerminalView)
            view.stopFollowingSystemScrollerStyle()
            pane.scrollerStyle = style
            try await expectSplitGrid(pane, marker: "initial")
        }
        try await resize(grow, shrink, focused: second, sibling: first, along: direction)
        try app.pressFocusPaneShortcut(in: window)
        try await resize(grow, shrink, focused: first, sibling: second, along: direction)
        #expect(first.scrollerStyle == style && second.scrollerStyle == style)
    }

    private func resize(
        _ grow: NSMenuItem, _ shrink: NSMenuItem, focused: LocalProcessTerminalView,
        sibling: LocalProcessTerminalView, along direction: SplitDirection
    ) async throws {
        let window = try #require(focused.window)
        let initial = direction.extent(in: focused.frame.size)
        let other = direction.extent(in: sibling.frame.size)
        let grid = focused.terminalDimensions
        let otherGrid = sibling.terminalDimensions
        try performResize(grow)
        #expect(direction.extent(in: focused.frame.size) > initial)
        #expect(direction.extent(in: sibling.frame.size) < other)
        expectLargerGrid(focused.terminalDimensions, than: grid, along: direction)
        expectLargerGrid(otherGrid, than: sibling.terminalDimensions, along: direction)
        #expect(window.firstResponder === focused)
        #expect(window.accessibilityFocusedUIElement as? NSView === focused)
        try await expectSplitGrid(focused, marker: "larger")
        try await expectSplitGrid(sibling, marker: "smaller")
        try performResize(shrink)
        #expect(abs(direction.extent(in: focused.frame.size) - initial) <= 1)
        #expect(abs(direction.extent(in: sibling.frame.size) - other) <= 1)
        #expect(window.firstResponder === focused)
        #expect(focused.terminalDimensions == grid)
        #expect(sibling.terminalDimensions == otherGrid)
        try await expectSplitGrid(focused, marker: "restored-f")
        try await expectSplitGrid(sibling, marker: "restored-s")
    }

    private func expectLargerGrid(
        _ larger: TerminalDimensions, than smaller: TerminalDimensions,
        along direction: SplitDirection
    ) {
        if direction == .right {
            #expect(larger.cols > smaller.cols && larger.rows == smaller.rows)
        } else {
            #expect(larger.rows > smaller.rows && larger.cols == smaller.cols)
        }
    }

    private func performResize(_ item: NSMenuItem) throws {
        let menu = try #require(item.menu)
        menu.update()
        try #require(item.isEnabled)
        menu.performActionForItem(at: menu.index(of: item))
    }

    @Test(arguments: [104, 121])
    func resizeStopsAtEachShortSplitLimit(available: CGFloat) throws {
        let app = AppFixture(splitFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.terminalWindow)
        try app.splitPane(.below, in: controller)
        let split = try #require(controller.terminal.superview?.superview as? NSSplitView)
        let chrome = try #require(window.contentView).bounds.height - split.bounds.height
        // Exercise these exact divider bounds independently of the system title bar height.
        window.minSize.height = 0
        window.setContentSize(
            NSSize(width: 320, height: chrome + split.dividerThickness + available))
        window.layoutTerminalPanes(dividerFraction: nil, minimumViewportSizes: [])
        try #require(split.bounds.height - split.dividerThickness == available)
        let menu = try #require(app.application.mainMenu?.item(withTitle: "Window")?.submenu)
        for title in ["Grow Pane", "Shrink Pane"] {
            let item = try #require(menu.item(withTitle: title))
            menu.update()
            if available > 104 { try resizeToLimit(item) }
            #expect(!item.isEnabled)
            let primary = try #require(split.arrangedSubviews.first)
            #expect(primary.frame.height == (title == "Grow Pane" ? 52 : available - 52))
        }
    }

    @Test(arguments: [SplitDirection.right, .below])
    func resizeMenuStopsAtEachLimitAndRejectsStaleActions(_ direction: SplitDirection) throws {
        let app = AppFixture(splitFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.terminalWindow)
        try app.splitPane(direction, in: controller)
        let menu = try #require(app.application.mainMenu?.item(withTitle: "Window")?.submenu)
        for title in ["Grow Pane", "Shrink Pane"] {
            let item = try #require(menu.item(withTitle: title))
            try resizeToLimit(item)
            let limit = try #require(window.splitDividerFraction)
            #expect(title == "Grow Pane" ? limit < 0.5 : limit > 0.5)
            let action = try #require(item.action)
            try #require(app.application.sendAction(action, to: app.delegate, from: item))
            #expect(window.splitDividerFraction == limit)
            try expectDividerLimit(limit, in: controller.terminal)
        }
        try expectFindAtLimit(in: controller.terminal, app: app)
    }

    private func expectDividerLimit(_ limit: Double, in pane: NSView) throws {
        let split = try #require(pane.superview?.superview as? TerminalSplitView)
        let divider = try #require(
            split.accessibilitySplitters()?.first as? any NSAccessibilityProtocol)
        let initial = try #require(split.primaryExtent)
        let size = split.direction.extent(in: split.bounds.size) - split.dividerThickness
        divider.setAccessibilityValue(NSNumber(value: limit < 0.5 ? 36 : size - 36))
        split.layoutSubtreeIfNeeded()
        #expect(split.primaryExtent == initial)
    }

    func expectFindAtLimit(
        in pane: LocalProcessTerminalView, app: AppFixture,
        whileEditing changeLayout: () throws -> Void = {}
    ) throws {
        let window = try #require(pane.window)
        try app.press("f", keyCode: UInt16(kVK_ANSI_F), in: window)
        let bar = try activeFindBar(in: pane)
        let field = try #require(findSearchField(in: bar))
        let editor = try #require(field.currentEditor() as? NSTextView)
        try chooseFindItem("Regular Expression", in: field)
        try app.type("[", keyCode: UInt16(kVK_ANSI_LeftBracket), in: editor)
        try changeLayout()
        try expectInvalidFindVisible(in: pane, editor: editor)
    }

    func expectInvalidFindVisible(in pane: NSView, editor: NSTextView) throws {
        let window = try #require(pane.window)
        window.contentView?.layoutSubtreeIfNeeded()
        let bar = try activeFindBar(in: pane)
        let field = try #require(findSearchField(in: bar))
        #expect(window.firstResponder === editor)
        #expect(field.currentEditor() === editor)
        #expect(field.stringValue == "[")
        try expectFindFits(bar: bar, field: field, in: pane)
        let feedback = try #require(visibleFindFeedback(in: bar).first)
        #expect(feedback.stringValue == invalidPatternMessage)
        try expectFindFeedbackFits(feedback, in: bar)
    }

    private func resizeToLimit(_ item: NSMenuItem) throws {
        let menu = try #require(item.menu)
        menu.update()
        try #require(item.isEnabled)
        for _ in 0..<12 where item.isEnabled {
            try performResize(item)
            menu.update()
        }
        #expect(!item.isEnabled)
    }
}
