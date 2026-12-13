// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
func startupSession(_ frame: CGRect) -> any TerminalSession {
    #if MOON_RABBIT_ACCESSIBILITY_TESTS
        let clipboard = ProcessInfo.processInfo.environment["MOON_RABBIT_AUDIT_CLIPBOARD"].map {
            NSPasteboard(name: NSPasteboard.Name($0))
        }
        // Show the requested destination to XCTest without launching an external app.
        return SwiftTermSession(
            frame: frame, clipboardPasteboard: clipboard ?? .general,
            openRelativeFile: { _, url in
                let alert = NSAlert()
                alert.messageText = "File open requested"
                alert.informativeText = url.lastPathComponent
                alert.runModal()
            })
    #else
        return SwiftTermSession(frame: frame)
    #endif
}
