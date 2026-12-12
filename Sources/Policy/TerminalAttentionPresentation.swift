// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

struct TerminalAttentionPresentation {
    static let detached = Self(customTitle: nil, splitPosition: nil)

    let customTitle: String?
    let splitPosition: String?

    func notificationBody(directory: String?) -> String {
        let folder = TerminalTabTitle.label(
            directory: directory, homeDirectory: "", shellName: "Terminal")
        let source = shortLabel(customTitle) ?? shortLabel(folder) ?? "Terminal"
        return splitPosition.map { "\(source) · \($0)" } ?? source
    }

    static func dockBadgeLabel(blockedPaneCount: Int) -> String? {
        blockedPaneCount > 0 ? String(blockedPaneCount) : nil
    }

    private func shortLabel(_ candidate: String?) -> String? {
        guard let candidate else { return nil }
        let disallowed = CharacterSet.controlCharacters.union(.newlines)
        let scalars = candidate.unicodeScalars.prefix(64).map {
            disallowed.contains($0) ? " " : $0
        }
        return TerminalTabTitle.explicit(String(String.UnicodeScalarView(scalars)))
    }
}
