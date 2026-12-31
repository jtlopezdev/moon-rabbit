// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

extension TerminalApplicationDelegate {
    func makeApplicationMenu() -> NSMenu {
        let application = NSMenu()
        application.addCommand(
            "About \(MoonRabbit.displayName)", #selector(showAboutMoonRabbit(_:)), target: self)
        if let updater { application.addItem(updater.makeMenuItem()) }
        if copyActivity != nil {
            application.addCommand(
                "Engine Activity…", #selector(showEngineActivity(_:)), target: self)
            application.addCommand("Copy Activity…", #selector(showCopyActivity(_:)), target: self)
        }
        application.addCommand(
            "Enable Desktop Notifications…", #selector(enableDesktopNotifications(_:)), target: self
        )
        if let secureKeyboard { application.addItem(secureKeyboard.makeMenuItem()) }
        application.addItem(.separator())
        application.addCommand(
            "Hide \(MoonRabbit.displayName)", #selector(NSApplication.hide(_:)), key: "h",
            target: NSApplication.shared)
        application.addItem(.separator())
        application.addCommand(
            "Quit \(MoonRabbit.displayName)", #selector(NSApplication.terminate(_:)), key: "q")
        return application
    }
}
