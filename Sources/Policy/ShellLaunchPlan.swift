// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

struct ShellLaunchPlan: Equatable {
    let executable: String
    let arguments: [String]
    let argumentZero: String
    let directory: String

    static func login(shell: String?, homeDirectory: String) -> Self {
        if let shell, shell.hasPrefix("/"), let name = shell.split(separator: "/").last {
            return Self(
                executable: shell, arguments: [], argumentZero: "-\(name)",
                directory: homeDirectory)
        }
        return Self(
            executable: "/bin/zsh", arguments: [], argumentZero: "-zsh", directory: homeDirectory)
    }

    func startingIn(_ directory: String?) -> Self {
        guard let directory else { return self }
        return Self(
            executable: executable, arguments: arguments, argumentZero: argumentZero,
            directory: directory)
    }

}
