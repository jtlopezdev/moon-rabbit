// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MoonRabbit

extension SharingSplit {
    func pair(ready: String = "input-ready") async throws {
        try await waitFor("the job to choose in the split") {
            self.recipient.terminal.string.contains(ready)
        }
        try fixture.chooseRecipient()
        try #require(controller.draftPairing?.recipient?.pane?.session === recipient)
        try await begin(ready: ready)
    }

    func control(_ title: String) throws -> NSButton {
        let sidebar = try #require(window.sharingSidebar)
        let host: NSView = sidebar.panel ?? sidebar
        let button = try #require(visibleButton(title, in: host))
        try #require(button.isEnabled && !button.isHiddenOrHasHiddenAncestor)
        return button
    }

    private func visibleButton(_ title: String, in view: NSView) -> NSButton? {
        if view.isHidden { return nil }
        if let button = view as? NSButton, button.title == title { return button }
        return view.subviews.lazy.compactMap { visibleButton(title, in: $0) }.first
    }

    func menu(for title: String) throws -> NSMenu {
        let popup = try #require(try control(title) as? NSPopUpButton)
        let menu = try #require(popup.menu)
        try #require(menu.delegate?.menuNeedsUpdate?(menu) != nil)
        menu.update()
        return menu
    }

    func destinationMenu() throws -> NSMenu {
        let target = try #require(controller.draftPairing?.recipient)
        let popup = try control(target.position)
        try #require(popup.toolTip != nil && popup.accessibilityLabel() == "Draft destination")
        return try menu(for: target.position)
    }

    func disconnect() throws {
        let menu = try destinationMenu()
        let disconnect = try #require(menu.item(withTitle: "Disconnect"))
        try #require(disconnect.isEnabled)
        menu.performActionForItem(at: menu.index(of: disconnect))
    }

    func review() throws -> NSButton {
        let target = try #require(controller.draftPairing?.recipient)
        let button = try control("Review Draft")
        try #require(
            button.accessibilityLabel() == "Review Draft in \(target.position.capitalized)")
        try #require(button.window === window && button.frame.width > 0)
        button.performClick(nil)
        try #require(controller.focusedCommandSession === recipient)
        try #require(!recipient.view.isHiddenOrHasHiddenAncestor)
        return try control("Insert Draft")
    }
}
