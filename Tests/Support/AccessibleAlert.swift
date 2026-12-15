// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Testing

@testable import MoonRabbit

extension AppFixture {
    func sendEscape(to window: NSWindow) throws {
        let event = try keyEvent("\u{1B}", keyCode: UInt16(kVK_Escape), in: window, modifiers: [])
        application.sendEvent(event)
    }
}

extension TerminalWindowTests {
    func accessibleAlertButton(_ title: String, in content: NSView) throws -> NSButton {
        let button = try #require(alertButton(title, in: content))
        #expect(!button.isHiddenOrHasHiddenAncestor && !button.visibleRect.isEmpty)
        #expect(button.isEnabled && button.cell?.accessibilityRole() == .button)
        #expect(button.accessibilityTitle() == button.title)
        let sheet = try #require(button.window)
        let titles = alertStrings(in: sheet, role: .button) { $0.accessibilityTitle() }
        #expect(titles.contains(title))
        try expectButtonTarget(button)
        return button
    }

    func verifyLongDestination(_ path: String, label: String, in content: NSView, app: AppFixture)
        throws
    {
        let text = try #require(firstSubview(NSTextView.self, in: content))
        #expect(!text.isEditable && text.isSelectable)
        #expect(text.accessibilityLabel() == label)
        #expect(text.accessibilityValue() == path)
        let scroll = try #require(text.enclosingScrollView)
        #expect(scroll.visibleRect.contains(scroll.bounds))
        let viewport = scroll.accessibilityFrame()
        let sheet = try #require(text.window)
        #expect(sheet.frame.contains(viewport))
        let glyphs = text.accessibilityFrame(for: NSRange(location: 0, length: path.utf16.count))
        #expect(!glyphs.isEmpty && glyphs.height > viewport.height)
        #expect(glyphs.minX >= viewport.minX - 1)
        #expect(glyphs.maxX <= viewport.maxX + 1)
        #expect(scroll.contentSize.height < text.bounds.height)
        #expect(text.visibleRect.minY == 0)
        let flags: NSEvent.ModifierFlags = [.command, .numericPad, .function]
        try app.type("\u{F701}", keyCode: UInt16(kVK_DownArrow), in: text, modifiers: flags)
        #expect(text.selectedRange() == NSRange(location: path.utf16.count, length: 0))
        #expect(text.visibleRect.minX == 0)
        #expect(text.visibleRect.maxY >= text.bounds.maxY - 1)
        try app.type("\u{F700}", keyCode: UInt16(kVK_UpArrow), in: text, modifiers: flags)
        #expect(text.visibleRect.minY == 0)
    }

    func staticTextValues(in parent: any NSAccessibilityProtocol) -> [String] {
        alertStrings(in: parent, role: .staticText) { $0.accessibilityValue() as? String }
    }

    private func alertStrings(
        in parent: any NSAccessibilityProtocol, role: NSAccessibility.Role,
        value: (any NSAccessibilityProtocol) -> String?
    ) -> [String] {
        guard let children = parent.accessibilityChildren() else { return [] }
        return children.compactMap { $0 as? any NSAccessibilityProtocol }.flatMap {
            child -> [String] in
            if child.accessibilityRole() == role, let text = value(child) {
                #expect(!child.accessibilityFrame().isEmpty)
                return [text]
            }
            return alertStrings(in: child, role: role, value: value)
        }
    }
}
