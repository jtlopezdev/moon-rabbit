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

    func frontController(in controllers: [TerminalWindowController])
        -> TerminalWindowController?
    {
        let focused = [key, main].compactMap { $0 }
        return (focused + ordered).lazy.compactMap { window in
            let owner = window.sheetParent ?? window
            return controllers.first { $0.window === owner }
        }.first
    }
}
