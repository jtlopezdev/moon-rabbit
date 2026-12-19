// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalApplicationDelegate {
    @objc func enableDesktopNotifications(_ sender: Any?) {
        notifications?.requestPermission { [weak self] result in
            guard let self, isRunning, pendingClosePrompt == nil else { return }
            showNotificationPermissionResult(result, in: availableSheetWindow)
        }
    }
}

@MainActor
func showNotificationPermissionResult(_ result: Result<Bool, any Error>, in window: NSWindow?) {
    let content: (title: String, detail: String)
    switch result {
    case .success(true): return
    case .success(false):
        content = (
            "Desktop Notifications Are Off",
            "Allow \(MoonRabbit.displayName) in System Settings > Notifications."
        )
    case .failure(let error):
        content = ("Couldn’t Enable Desktop Notifications", error.localizedDescription)
    }
    let alert = NSAlert()
    alert.messageText = content.title
    alert.informativeText = content.detail
    alert.addButton(withTitle: "OK")
    alert.present(in: window)
}
