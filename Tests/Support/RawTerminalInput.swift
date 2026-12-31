@testable import MoonRabbit

extension TerminalWindowTests {
    func rawInputReader(in home: URL, bracketed: Bool = false) -> ShellLaunchPlan {
        let mode = bracketed ? #"\033[?2004h"# : ""
        let script = #"""
            /bin/stty raw -echo || exit 1
            exec 3>bytes
            printf '\#(mode)input-ready\r\n'
            while IFS= read -r -k 1 byte; do printf '%s' "$byte" >&3; done
            """#
        return ShellLaunchPlan(
            executable: "/bin/zsh", arguments: ["-f", "-c", script], argumentZero: "zsh",
            directory: home.path)
    }

    func inputReader(
        in home: URL? = nil, bracketed: Bool = false,
        make: (ShellLaunchPlan) -> AppFixture = { AppFixture($0) }
    ) async throws -> (AppFixture, SystemAppearanceTerminalView, URL) {
        let home = try home ?? temporaryHome()
        let app = make(rawInputReader(in: home, bracketed: bracketed)).scoped()
        return (
            app, try await readyInputReader(in: app.delegate.controllers.first?.terminal),
            home.appending(path: "bytes")
        )
    }

    func readyInputReader(in view: NSView?) async throws -> SystemAppearanceTerminalView {
        let terminal = try #require(view as? SystemAppearanceTerminalView)
        try await eventually(terminal.visibleRowsText(0..<8).contains("input-ready"))
        return terminal
    }
}

@MainActor
func verifyPastedBytes(_ expected: Data, at bytes: URL) async throws {
    try await waitFor("the child to record the complete input") {
        guard let data = try? Data(contentsOf: bytes) else { return false }
        return data.count >= expected.count
    }
    await drainTerminalCallbacks()
    let recorded = try Data(contentsOf: bytes)
    if recorded != expected {
        let offset = zip(recorded, expected).prefix { $0 == $1 }.count
        try #require(
            recorded == expected,
            "First difference at byte \(offset) of \(recorded.count). Stop before further input."
        )
    }
}
