@testable import MoonRabbit

func shellFixture(_ script: String) -> ShellLaunchPlan {
    ShellLaunchPlan(
        executable: "/bin/sh", arguments: ["-c", script], argumentZero: "sh",
        directory: "/private/tmp")
}

@MainActor
final class ShellProbe {
    enum End: Equatable {
        case exited(Int32?)
        case launchFailed
    }

    let session: any TerminalSession
    private(set) var endings: [End] = []

    init(
        makeSession: TerminalSessionFactory,
        onEnd: @escaping @MainActor (any TerminalSession) -> Void = { _ in }
    ) {
        session = makeSession(TerminalWindow.defaultContentRect)
        session.onEvent = { [weak self] event in
            guard let self else { return }
            switch event {
            case .exited(let code): endings.append(.exited(code))
            case .launchFailed: endings.append(.launchFailed)
            default: return
            }
            onEnd(session)
        }
    }

    func waitForEnd() async throws {
        try await waitFor("the shell probe to finish") { !self.endings.isEmpty }
        await drainTerminalCallbacks()
    }
}
