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
        let panel = try #require(window.sharingSidebar?.panel)
        let button = try #require(alertButton(title, in: panel))
        try #require(button.isEnabled && !button.isHiddenOrHasHiddenAncestor)
        return button
    }

    func review() throws -> NSButton {
        let target = try #require(controller.draftPairing?.recipient)
        let button = try control("Review in \(target.position.capitalized)")
        try #require(button.window === window && button.frame.width > 0)
        button.performClick(nil)
        try #require(controller.focusedCommandSession === recipient)
        try #require(!recipient.view.isHiddenOrHasHiddenAncestor)
        return try control("Insert Draft")
    }
}
