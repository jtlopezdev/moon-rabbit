// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

enum ShellEnvironment {
    static let terminalName = "xterm-256color"

    static func entries(
        inheriting parent: [String: String], overriding overrides: [String: String] = [:]
    ) -> [String] {
        let inheritedKeys = ["DISPLAY", "HOME", "LANG", "LOGNAME", "SSH_AUTH_SOCK", "USER"]
        var environment = parent.filter { name, _ in
            name.hasPrefix("LC_") || inheritedKeys.contains(name)
        }
        if environment["LANG", default: ""].isEmpty {
            environment["LANG"] = "en_US.UTF-8"
        }
        environment["TERM"] = terminalName
        environment["COLORTERM"] = "truecolor"
        environment.merge(overrides) { _, new in new }
        return environment.map { "\($0.key)=\($0.value)" }.sorted()
    }
}
