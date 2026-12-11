// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
func postTerminalAccessibilityAnnouncement(_ window: NSWindow, _ message: String) {
    NSAccessibility.post(
        element: window, notification: .announcementRequested,
        userInfo: [
            .announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
}
