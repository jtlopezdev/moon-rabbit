// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
func startupSession(_ frame: CGRect) -> any TerminalSession {
    startupSession(frame, copyActivity: nil)
}

@MainActor
func startupSession(
    _ frame: CGRect, copyActivity: TerminalCopyActivity?,
    trialEnvironment: [String: String] = ProcessInfo.processInfo.environment
) -> any TerminalSession {
    #if DEBUG || MOON_RABBIT_EXPERIMENTAL
        if trialEnvironment["MOON_RABBIT_PRISM_LIVE"] == "1" {
            let session = PrismSession(frame: frame)
            if let copyActivity { session.terminal.recordCopy(with: copyActivity) }
            return session
        }
    #endif
    #if MOON_RABBIT_ACCESSIBILITY_TESTS
        let clipboard = auditClipboard
        // Show the requested destination to XCTest without launching an external app.
        let session = SwiftTermSession(
            frame: frame, clipboardPasteboard: clipboard ?? .general,
            openRelativeFile: { _, url in
                let alert = NSAlert()
                alert.messageText = "File open requested"
                alert.informativeText = url.lastPathComponent
                alert.runModal()
            })
        if let name = ProcessInfo.processInfo.environment["MOON_RABBIT_AUDIT_FIND"] {
            session.terminal.findPasteboard = NSPasteboard(name: NSPasteboard.Name(name))
        }
    #else
        let session = SwiftTermSession(frame: frame)
    #endif
    session.terminal.copyActivity = copyActivity
    return session
}
