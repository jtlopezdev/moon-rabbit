// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
struct TerminalAttentionEnvironment {
    var isApplicationActive: @MainActor () -> Bool = { NSApplication.shared.isActive }
    var keyWindow: @MainActor () -> NSWindow? = { NSApplication.shared.keyWindow }
    var requestDockAttention: @MainActor () -> Void = {
        _ = NSApplication.shared.requestUserAttention(.informationalRequest)
    }

    var keyTerminalWindow: TerminalWindow? {
        let key = keyWindow()
        return (key?.sheetParent ?? key) as? TerminalWindow
    }

    func exposure(in window: TerminalWindow?, paneIsActive: Bool) -> TerminalPaneExposure {
        let selected = window?.tabGroup?.selectedWindow ?? window
        return TerminalPaneExposure(
            applicationIsActive: isApplicationActive(),
            windowIsKey: window != nil && keyTerminalWindow === window && selected === window,
            paneIsActive: paneIsActive)
    }
}
