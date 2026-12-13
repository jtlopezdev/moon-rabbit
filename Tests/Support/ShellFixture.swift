@testable import MoonRabbit

func shellFixture(_ script: String) -> ShellLaunchPlan {
    ShellLaunchPlan(
        executable: "/bin/sh", arguments: ["-c", script], argumentZero: "sh",
        directory: "/private/tmp")
}

@MainActor
func runShellProbe(_ plan: ShellLaunchPlan, parentEnvironment: [String: String]) async throws {
    let session = SwiftTermSession(
        frame: TerminalWindow.defaultContentRect, parentEnvironment: parentEnvironment)
    defer { session.close() }
    var end: TerminalSessionEvent?
    session.onEvent = { event in
        switch event {
        case .exited, .launchFailed: end = event
        default: break
        }
    }
    session.launch(plan)
    try await waitFor("the shell probe to finish") { end != nil }
    guard case .exited(0) = end else {
        throw WaitFailure.shellExited(String(describing: end))
    }
}
