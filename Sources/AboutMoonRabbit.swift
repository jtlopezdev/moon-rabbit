// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

func readBuildRevision() -> String {
    guard let url = Bundle.main.url(forResource: "MoonRabbitBuildRevision", withExtension: "txt"),
        let stamp = try? String(contentsOf: url, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
        !stamp.isEmpty
    else { return "unknown" }
    return stamp
}

extension TerminalApplicationDelegate {
    func makeApplicationMenu() -> NSMenu {
        let application = NSMenu()
        application.addItem(
            withTitle: "About Moon Rabbit", action: #selector(showAboutMoonRabbit(_:)),
            keyEquivalent: ""
        ).target = self
        application.addItem(.separator())
        application.addItem(
            withTitle: "Quit Moon Rabbit", action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        return application
    }

    @objc private func showAboutMoonRabbit(_ sender: Any?) {
        let credits = NSAttributedString(string: "Source revision \(buildRevision)")
        NSApplication.shared.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}
