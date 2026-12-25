// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
struct TerminalWindowSelection {
    let key: NSWindow?
    let main: NSWindow?
    let ordered: [NSWindow]

    static func read(in application: NSApplication) -> Self {
        Self(
            key: application.keyWindow, main: application.mainWindow,
            ordered: application.orderedWindows)
    }

    // Workspace restoration considers only live terminal windows. Menu commands also
    // stop at a reader, even when a utility panel or a sheet has the keyboard.
    func frontController(in controllers: [TerminalWindowController])
        -> TerminalWindowController?
    {
        firstMatch { owner in controllers.first { $0.window === owner } }
    }

    func frontCommandWindow(in controllers: [TerminalWindowController]) -> NSWindow? {
        firstMatch { owner in
            if owner is TerminalReadingWindow { return owner }
            return controllers.first { $0.window === owner }?.window
        }
    }

    private func firstMatch<Value>(_ match: (NSWindow) -> Value?) -> Value? {
        let focused = [key, main].compactMap { $0 }
        for window in focused + ordered {
            if let result = match(window.sheetParent ?? window) { return result }
        }
        return nil
    }
}

extension NSWindow {
    var canRevealTerminalTab: Bool {
        attachedSheet == nil && tabGroup?.selectedWindow?.attachedSheet == nil
    }

    func revealTerminalTab() {
        tabGroup?.selectedWindow = self
        makeKeyAndOrderFront(nil)
    }
}

@MainActor
func announceTerminalStatus(in window: NSWindow, message: String) {
    NSAccessibility.post(
        element: window, notification: .announcementRequested,
        userInfo: [
            .announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
}
