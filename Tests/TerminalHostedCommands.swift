// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import AppKitTesting
import Testing

@testable import MoonRabbit

extension HostedTerminal {
    // Use production menu items with controlled window selection. No global menu installation.
    func verify(
        _ title: String, in group: String, shortcut: PreparedWindow.Shortcut,
        effect: () throws -> Bool
    ) throws {
        let root = application.makeMenu(windowMenu: application.makeWindowMenu())
        let menu =
            group == "Find"
            ? root.item(withTitle: "Edit")?.submenu?.item(withTitle: group)?.submenu
            : root.item(withTitle: group)?.submenu
        let item = try #require(menu?.item(withTitle: title))
        try prepared.verify(shortcut, item: item, target: application, effect: effect)
    }

    func selectAll(in field: Element) throws {
        let root = application.makeMenu(windowMenu: application.makeWindowMenu())
        let item = try #require(
            root.item(withTitle: "Edit")?.submenu?.item(withTitle: "Select All"))
        try withExtendedLifetime(root) { try prepared.verifySelectAll(item, in: field) }
    }

    func switchToLeft() throws {
        try #require(try !left.element.isFocused)
        try verify(
            "Focus Other Pane", in: "Window",
            shortcut: .init("O", keyCode: 31, modifiers: [.command, .shift])
        ) { try left.element.isFocused }
    }

    func closeLeftPane(keeping right: HostedPane) throws {
        try #require(try left.element.isFocused)
        try #require(try host.byRole(.textArea, name: "Terminal").all().count == 2)
        try verify("Close", in: "File", shortcut: .init("w", keyCode: 13)) {
            try right.element.isFocused && host.byRole(.textArea, name: "Terminal").all().count == 1
        }
    }
}
