@testable import MoonRabbit

func shellFixture(_ script: String) -> ShellLaunchPlan {
    ShellLaunchPlan(
        executable: "/bin/sh", arguments: ["-c", script], argumentZero: "sh",
        directory: "/private/tmp")
}
