// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Sparkle

@MainActor
func configuredUpdater() -> SPUStandardUpdaterController? {
    guard let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
        !feed.isEmpty
    else { return nil }
    return SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
}

func readBuildRevision() -> String {
    guard let url = Bundle.main.url(forResource: "MoonRabbitBuildRevision", withExtension: "txt"),
        let stamp = try? String(contentsOf: url, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
        !stamp.isEmpty
    else { return "unknown" }
    return stamp
}

private func aboutCredits(revision: String) -> NSAttributedString {
    var releaseLink = AttributedString("Release Notes & Downloads")
    releaseLink.link = URL(string: "https://github.com/jtlopezdev/moon-rabbit/releases")
    let credits = AttributedString(
        """


        © 2026 James Lopez · GPL-3.0-or-later
        Built with SwiftTerm

        Source revision
        \(revision)
        """)
    return NSAttributedString(releaseLink + credits)
}

extension TerminalApplicationDelegate {
    func makeApplicationMenu() -> NSMenu {
        let application = NSMenu()
        application.addItem(
            withTitle: "About Moon Rabbit", action: #selector(showAboutMoonRabbit(_:)),
            keyEquivalent: ""
        ).target = self
        if let updaterController {
            application.addItem(
                withTitle: "Check for Updates…",
                action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
                keyEquivalent: ""
            ).target = updaterController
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
            withTitle: "Hide Moon Rabbit", action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        ).target = NSApplication.shared
        application.addItem(.separator())
        application.addItem(
            withTitle: "Quit Moon Rabbit", action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
    }

    @objc private func showAboutMoonRabbit(_ sender: Any?) {
        let credits = aboutCredits(revision: buildRevision)
        NSApplication.shared.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    func showNotificationPermissionResult(_ result: Result<Bool, any Error>, in window: NSWindow?) {
        let content: (title: String, detail: String)
        switch result {
        case .success(true): return
        case .success(false):
            content = (
                "Desktop Notifications Are Off",
                "Allow Moon Rabbit in System Settings > Notifications."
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

    var availableSheetWindow: NSWindow? {
        if let window = activeController?.window, window.canPresentSheet {
            return window
        }
        return controllers.lazy.compactMap(\.window).first(where: \.canPresentSheet)
    }
}
