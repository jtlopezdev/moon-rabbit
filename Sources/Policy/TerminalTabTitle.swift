// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

enum TerminalTabTitle {
    static func explicit(_ title: String) -> String? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func exited(status: Int32?) -> String {
        let title = "Moon Rabbit — Shell exited"
        guard let status, status != 0 else { return title }
        return "\(title) (status \(status))"
    }

    static func label(
        directory: String?, homeDirectory: String, shellName: String
    ) -> String {
        guard let directory, directory.hasPrefix("/") else { return shellName }
        let components = directory.split(separator: "/")
        guard let name = components.last else { return "/" }
        if homeDirectory.hasPrefix("/"), components == homeDirectory.split(separator: "/") {
            return "~"
        }
        return String(name)
    }
}
