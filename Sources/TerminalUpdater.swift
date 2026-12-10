// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Sparkle

@MainActor
final class TerminalUpdater {
    private let controller: SPUStandardUpdaterController

    init?(feedURL: String?, delegate: SPUUpdaterDelegate? = nil) {
        guard let feedURL, !feedURL.isEmpty else { return nil }
        controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: delegate, userDriverDelegate: nil)
    }

    func makeMenuItem() -> NSMenuItem {
        let item = NSMenuItem(
            title: "Check for Updates…",
            action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
        item.target = controller
        return item
    }
}
