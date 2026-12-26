// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Never search the working directory, the shell's PATH, or existing servers.
struct CodexInstallation {
    let executable: URL
    var arguments: [String] = []
    var environment: [String: String]

    static func locate(
        home: String = FileManager.default.homeDirectoryForCurrentUser.path,
        executable: (String) -> Bool = FileManager.default.isExecutableFile(atPath:)
    ) -> Self? {
        let folders = [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
        let paths = folders.map { $0 + "/codex" }
        guard let path = paths.first(where: executable) else {
            return nil
        }
        var environment = [
            "PATH": (folders + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]).joined(separator: ":"),
            "HOME": home, "USER": NSUserName(), "LANG": "en_US.UTF-8",
        ]
        environment["TMPDIR"] = NSTemporaryDirectory()
        return Self(
            executable: URL(fileURLWithPath: path).resolvingSymlinksInPath(),
            environment: environment)
    }

    private var options: [String] {
        arguments + ["-c", "check_for_update_on_startup=false", "-c", #"sandbox_mode="read-only""#]
    }

    func process(directory: String, temporary: URL) -> Process {
        let child = Process()
        child.executableURL = executable
        child.currentDirectoryURL = URL(fileURLWithPath: directory)
        child.arguments =
            options + [
                "--no-daemon", "app-server", "--listen", "unix://\(temporary.path)/server.sock",
                "--log-dir", temporary.appendingPathComponent("logs").path,
            ]
        child.environment = environment
        child.standardInput = FileHandle.nullDevice
        child.standardOutput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        return child
    }

    func client(directory: String, server: CodexEndpoint) -> ShellLaunchPlan {
        // Existing PTY job guards require a distinct foreground job. The
        // script receives only positional arguments, never interpolated text.
        let job = ["-c", "set -m || exit 2\n\"$@\"\nexit $?", "bash", executable.path]
        let parameters = ["--remote", "unix://" + server.path, "--no-alt-screen", "-C", directory]
        return ShellLaunchPlan(
            executable: "/bin/bash", arguments: job + options + parameters, argumentZero: "bash",
            directory: directory, environment: environment)
    }
}
