@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func hideShortcutHidesTheAppAndKeepsItsShell() async throws {
        let app = AppFixture(.prompt("'ready\\n'"))
        defer {
            app.application.unhide(nil)
            app.close()
        }
        let (controller, window) = try app.firstWindow()
        try await waitFor("the shell to start") { controller.terminal.process.running }

        try app.press("h", keyCode: 4, in: window)
        try await waitFor("the app to hide") { app.application.isHidden }
        #expect(controller.terminal.process.running)
        #expect(!window.isVisible)
    }
}
