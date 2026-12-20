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

private func aboutCredits(revision: String) -> NSAttributedString {
    var releaseLink = AttributedString("Release Notes & Downloads")
    releaseLink.link = URL(string: "https://github.com/jtlopezdev/moon-rabbit/releases")
    let credits = AttributedString(
        """


        © 2026 James Lopez · GPL-3.0-or-later
        Moon Prism terminal · SwiftTerm PTY

        Source revision
        \(revision)
        """)
    return NSAttributedString(releaseLink + credits)
}

extension TerminalApplicationDelegate {
    @objc func showAboutMoonRabbit(_ sender: Any?) {
        let credits = aboutCredits(revision: buildRevision)
        NSApplication.shared.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}
