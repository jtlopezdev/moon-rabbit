import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func quitRestoresTheKnownDirectoryAfterItsShellExits(explicitTitleFirst: Bool) async throws {
        let defaults = AppFixture.isolatedDefaults()
        try await saveWorkspaceWithExitedShell(
            defaults: defaults, explicitTitleFirst: explicitTitleFirst)
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let tab = try #require(app.delegate.controllers.first)
        try await waitFor("the fresh shell to start in the previous shell's directory") {
            workspaceOutput(tab.terminal).contains("started:/private/etc")
        }
    }

    private func saveWorkspaceWithExitedShell(
        defaults: UserDefaults, explicitTitleFirst: Bool
    ) async throws {
        let app = AppFixture(
            directoryReportingShell, defaults: defaults,
            directoryTitlePolling: .init(isUnoccluded: { _ in true }))
        defer { app.close() }
        let tab = try #require(app.delegate.controllers.first)
        let window = try #require(tab.window)
        window.orderFrontRegardless()
        try await changeReportedDirectory(
            of: tab.terminal, in: window, explicitTitleFirst: explicitTitleFirst)

        tab.terminal.send(txt: "finish\n")
        try await waitFor("the shell to exit normally") {
            window.title == "Moon Rabbit — Shell exited"
        }
        try quitWorkspace(app)
        let data = try #require(defaults.data(forKey: "terminalWorkspace"))
        let snapshot = try JSONDecoder().decode(TerminalWorkspaceSnapshot.self, from: data)
        try #require(snapshot.groups.map(\.directories) == [["/private/etc"]])
    }

    private func changeReportedDirectory(
        of terminal: LocalProcessTerminalView, in window: NSWindow, explicitTitleFirst: Bool
    ) async throws {
        let session = try #require(terminal.processDelegate as? SwiftTermSession)
        let recorder = TerminalEventRecorder(session)
        terminal.processDelegate = recorder
        defer { terminal.processDelegate = session }
        if explicitTitleFirst { try await setFixtureTitle(in: terminal, window: window) }

        terminal.send(txt: "report\n")
        try await waitFor("the directory report to reach the pane") {
            recorder.events.contains(.directory)
        }
        if !explicitTitleFirst {
            #expect(window.tab.toolTip == "/private/etc")
            try await setFixtureTitle(in: terminal, window: window)
        }
        #expect(window.tab.toolTip == "/private/etc")
    }

    private func setFixtureTitle(in terminal: LocalProcessTerminalView, window: NSWindow)
        async throws
    {
        terminal.send(txt: "rename\n")
        try await waitFor("the explicit title") { window.title == "Build output" }
    }

    private var directoryReportingShell: ShellLaunchPlan {
        shellFixture(
            #"""
            while IFS= read -r command; do
                case "$command" in
                    rename) printf '\033]0;Build output\007' ;;
                    report) cd /private/etc || exit 1; printf '\033]7;file:///private/var\007' ;;
                    finish) break ;;
                esac
            done
            """#)
    }
}
