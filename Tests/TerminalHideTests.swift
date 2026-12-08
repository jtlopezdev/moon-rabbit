import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func hideShortcutHidesTheAppAndKeepsItsShell() async throws {
        let app = AppFixture(shellFixture("printf 'ready\\n'; IFS= read -r line"))
        defer {
            app.application.unhide(nil)
            app.close()
        }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try await waitFor("the shell to start") { controller.terminal.process.running }

        try app.press("h", keyCode: 4, in: window)
        try await waitFor("the app to hide") { app.application.isHidden }
        #expect(controller.terminal.process.running)
        #expect(!window.isVisible)
    }
}
