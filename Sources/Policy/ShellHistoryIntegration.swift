// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

struct ShellHistoryIntegration {
    let zshStartupDirectory: String?

    func environment(for argumentZero: String, zshDirectory: String?) -> [String: String] {
        guard argumentZero == "-zsh", let zshStartupDirectory else { return [:] }
        var environment = ["ZDOTDIR": zshStartupDirectory]
        environment["MOON_RABBIT_ZDOTDIR"] = zshDirectory
        return environment
    }
}
