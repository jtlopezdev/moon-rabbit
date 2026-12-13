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
        return button
    }

    func staticTextValues(in parent: any NSAccessibilityProtocol) -> [String] {
        guard let children = parent.accessibilityChildren() else { return [] }
        return children.compactMap { $0 as? any NSAccessibilityProtocol }.flatMap {
            child -> [String] in
            if child.accessibilityRole() == .staticText,
                let text = child.accessibilityValue() as? String
            {
                #expect(!child.accessibilityFrame().isEmpty)
                return [text]
            }
            return staticTextValues(in: child)
        }
    }
}
