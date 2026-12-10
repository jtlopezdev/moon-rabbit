// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

struct ShellLaunchPlan: Equatable {
    let executable: String
    let arguments: [String]
    let argumentZero: String
    let directory: String
    let environment: [String: String]

    var shellName: String { executable.split(separator: "/").last.map(String.init) ?? "Shell" }

    init(
        executable: String, arguments: [String], argumentZero: String, directory: String,
        environment: [String: String] = [:]
    ) {
        self.executable = executable
        self.arguments = arguments
        self.argumentZero = argumentZero
        self.directory = directory
        self.environment = environment
    }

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
            directory: directory, environment: environment)
    }

    func enablingHistory(_ integration: ShellHistoryIntegration, zshDirectory: String?) -> Self {
        guard arguments.isEmpty else { return self }
        let additions = integration.environment(for: argumentZero, zshDirectory: zshDirectory)
        return Self(
            executable: executable, arguments: arguments, argumentZero: argumentZero,
            directory: directory, environment: environment.merging(additions) { _, new in new })
    }

}
