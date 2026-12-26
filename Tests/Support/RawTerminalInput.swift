import AppKit
import Testing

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

    func readyInputReader(in app: AppFixture) async throws -> SystemAppearanceTerminalView {
        try await readyInputReader(in: app.delegate.controllers.first?.terminal)
    }

    func readyInputReader(in view: NSView?) async throws -> SystemAppearanceTerminalView {
        let terminal = try #require(view as? SystemAppearanceTerminalView)
        try await waitFor("the raw input reader") {
            terminal.visibleRowsText(0..<8).contains("input-ready")
        }
        return terminal
    }

    func verifyPastedBytes(_ expected: Data, at bytes: URL) async throws {
        try await waitFor("the child to record the complete input") {
            guard let data = try? Data(contentsOf: bytes) else { return false }
            return data.count >= expected.count
        }
        await drainTerminalCallbacks()
        let recorded = try Data(contentsOf: bytes)
        if recorded != expected {
            let offset = zip(recorded, expected).prefix { $0 == $1 }.count
            let value = recorded.dropFirst(offset).first.map(String.init) ?? "end"
            try #require(
                recorded == expected,
                "First difference at byte \(offset), received \(value). Stop before further input.")
        }
    }
}
