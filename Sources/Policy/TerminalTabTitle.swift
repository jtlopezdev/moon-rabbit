// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

enum TerminalTabTitle: Equatable {
    enum ShellEnd: Equatable {
        case exited(Int32?)
        case drainTimedOut(Int32?)
        case launchFailed

        var label: String {
            switch self {
            case .exited(let status):
                guard let status, status != 0 else { return "Shell exited" }
                return "Shell exited (status \(status))"
            case .drainTimedOut(let status):
                return Self.exited(status).label + " — Final output may be incomplete"
            case .launchFailed:
                return "Shell launch failed"
            }
        }
    }

    case standard(label: String, toolTip: String)
    case shellEnded(ShellEnd)

    var label: String {
        switch self {
        case .standard(let label, _): label
        case .shellEnded(let end): "Moon Rabbit — \(end.label)"
        }
    }

    var toolTip: String {
        if case .standard(_, let toolTip) = self { return toolTip }
        return label
    }

    func titlebarSubtitle(hasCustomTitle: Bool, attention: String) -> String {
        guard hasCustomTitle, case .shellEnded(let end) = self else { return attention }
        return attention.isEmpty ? end.label : "\(attention) – \(end.label)"
    }

    static func explicit(_ title: String) -> String? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func folderLabel(directory: String?, homeDirectory: String) -> String? {
        guard let directory, directory.hasPrefix("/") else { return nil }
        let home = homeDirectory.split(separator: "/")
        let components = directory.split(separator: "/")
        guard homeDirectory.hasPrefix("/"), !home.isEmpty, components.starts(with: home)
        else { return directory }
        let relative = components.dropFirst(home.count).joined(separator: "/")
        return relative.isEmpty ? "~" : "~/\(relative)"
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
