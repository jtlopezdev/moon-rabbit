// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@MainActor
func activateTestWindow(_ window: NSWindow) async throws {
    // A background Xcode test host drops clicks and may fail to resolve menu targets.
    if !NSApp.isActive {
        try #require(ProcessInfo.processInfo.environment["MOON_RABBIT_TEST_HOST"] == "1")
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.addsToRecentItems = false
        configuration.allowsRunningApplicationSubstitution = false
        configuration.promptsUserIfNeeded = false
        configuration.environment = ["MOON_RABBIT_TEST_HOST": "1"]
        let host = try await NSWorkspace.shared.openApplication(
            at: Bundle.main.bundleURL, configuration: configuration)
        try #require(host.processIdentifier == ProcessInfo.processInfo.processIdentifier)
    }
    window.makeKeyAndOrderFront(nil)
    do {
        try await waitFor("the test window to become key on an unlocked desktop") {
            NSApp.isActive && NSApp.keyWindow === window
        }
    } catch {
        print("Test host active: \(NSApp.isActive), window key: \(window.isKeyWindow)")
        throw error
    }
}
