// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
func startupSession(_ frame: CGRect) -> any TerminalSession {
    startupSession(frame, copyActivity: nil)
}

@MainActor
func startupSession(
    _ frame: CGRect, copyActivity: TerminalCopyActivity?
) -> any TerminalSession {
    let session = PrismSession(frame: frame)
    if let copyActivity { session.terminal.recordCopy(with: copyActivity) }
    #if MOON_RABBIT_ACCESSIBILITY_TESTS
        session.terminal.clipboard = auditClipboard ?? .general
        // Show the requested destination to XCTest without launching an external app.
        session.links.open = { url in
            let alert = NSAlert()
            alert.messageText = "File open requested"
            alert.informativeText = url.lastPathComponent
            alert.runModal()
        }
        if let name = ProcessInfo.processInfo.environment["MOON_RABBIT_AUDIT_FIND"] {
            session.terminal.findPasteboard = NSPasteboard(name: NSPasteboard.Name(name))
        }
    #endif
    return session
}
