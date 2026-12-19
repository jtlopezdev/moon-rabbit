// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalApplicationDelegate {
    func makeApplicationMenu() -> NSMenu {
        let application = NSMenu()
        application.addItem(
            withTitle: "About \(MoonRabbit.displayName)",
            action: #selector(showAboutMoonRabbit(_:)),
            keyEquivalent: ""
        ).target = self
        if let updater { application.addItem(updater.makeMenuItem()) }
        if copyActivity != nil {
            application.addItem(
                withTitle: "Engine Activity…", action: #selector(showEngineActivity(_:)),
                keyEquivalent: ""
            ).target = self
            application.addItem(
                withTitle: "Copy Activity…", action: #selector(showCopyActivity(_:)),
                keyEquivalent: ""
            ).target = self
        }
        application.addItem(
            withTitle: "Enable Desktop Notifications…",
            action: #selector(enableDesktopNotifications(_:)),
            keyEquivalent: ""
        ).target = self
        if let secureKeyboard { application.addItem(secureKeyboard.makeMenuItem()) }
        addApplicationCommands(to: application)
        return application
    }

    private func addApplicationCommands(to application: NSMenu) {
        application.addItem(.separator())
        application.addItem(
            withTitle: "Hide \(MoonRabbit.displayName)", action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        ).target = NSApplication.shared
        application.addItem(.separator())
        application.addItem(
            withTitle: "Quit \(MoonRabbit.displayName)",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
    }
}
