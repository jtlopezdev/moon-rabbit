// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
func startupSession(_ frame: CGRect) -> any TerminalSession {
    #if MOON_RABBIT_ACCESSIBILITY_TESTS
        let environment = ProcessInfo.processInfo.environment
        let clipboard = environment["MOON_RABBIT_AUDIT_CLIPBOARD"].map {
            NSPasteboard(name: NSPasteboard.Name($0))
        }
        // Show the requested destination to XCTest without launching an external app.
        let session = SwiftTermSession(
            frame: frame, clipboardPasteboard: clipboard ?? .general,
            openRelativeFile: { _, url in
                let alert = NSAlert()
                alert.messageText = "File open requested"
                alert.informativeText = url.lastPathComponent
                alert.runModal()
            })
        if let name = environment["MOON_RABBIT_AUDIT_FIND"] {
            guard let terminal = session.view as? SystemAppearanceTerminalView else {
                preconditionFailure("The accessibility fixture requires a private Find pasteboard.")
            }
            terminal.findPasteboard = NSPasteboard(name: NSPasteboard.Name(name))
        }
        return session
    #else
        return SwiftTermSession(frame: frame)
    #endif
}
