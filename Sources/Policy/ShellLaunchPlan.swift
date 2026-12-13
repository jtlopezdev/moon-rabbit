// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

struct ShellLaunchPlan: Equatable {
    let executable: String
    let arguments: [String]
    let argumentZero: String
    let directory: String
    private(set) var environment: [String: String]
    private(set) var fallbackDirectory: String?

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
        let executable: String
        let argumentZero: String
        if let shell, shell.hasPrefix("/"), let name = shell.split(separator: "/").last {
            executable = shell
            argumentZero = "-\(name)"
        } else {
            executable = "/bin/zsh"
            argumentZero = "-zsh"
        }
        return Self(
            executable: executable, arguments: [], argumentZero: argumentZero,
            directory: homeDirectory, environment: ["SHELL": executable])
    }

    func startingIn(_ directory: String?) -> Self {
        guard let directory else { return self }
        return Self(
            executable: executable, arguments: arguments, argumentZero: argumentZero,
            directory: directory, environment: environment)
    }

    // An explicitly opened folder is required. A restored or inherited
    // location can disappear between validation and the child's chdir.
    func inheriting(_ location: String?) -> Self {
        guard let location, location != directory else { return self }
        var plan = startingIn(location)
        plan.fallbackDirectory = directory
        return plan
    }

    func enablingHistory(_ integration: ShellHistoryIntegration, zshDirectory: String?) -> Self {
        guard arguments.isEmpty else { return self }
        let additions = integration.environment(for: argumentZero, zshDirectory: zshDirectory)
        var plan = self
        plan.environment.merge(additions) { _, new in new }
        return plan
    }

}
