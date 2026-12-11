import AppKit
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func dockBadgeCountsBlockedPanesWithoutDesktopNotifications() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        let dock = app.application.dockTile
        let previous = dock.badgeLabel
        defer {
            app.close()
            dock.badgeLabel = previous
        }
        let controller = try #require(app.delegate.controllers.first)
        let first = controller.terminal
        let second = try app.splitRight(in: controller)
        first.send(txt: "done-with-blocked-child\n")
        try await waitFor("one blocked pane in the Dock") { dock.badgeLabel == "1" }
        second.send(txt: "blocked\n")
        try await waitFor("two blocked panes in the Dock") { dock.badgeLabel == "2" }
        try await ProgramBadgeFixture.writeLine("notice-repeat-dock", in: second)
        await drainTerminalCallbacks()
        #expect(dock.badgeLabel == "2")
    }

    @Test
    func dockBadgeClearsAfterTheBlockedShellExitsOrItsWindowCloses() async throws {
        let app = AppFixture(ProgramBadgeFixture.shell)
        let dock = app.application.dockTile
        let previous = dock.badgeLabel
        defer {
            app.close()
            dock.badgeLabel = previous
        }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        try app.press("n", keyCode: 45, in: window)
        let other = try #require(app.delegate.controllers.last)
        let otherWindow = try #require(other.window)
        try #require(otherWindow !== window)
        controller.terminal.send(txt: "blocked\n")
        other.terminal.send(txt: "blocked\n")
        try await waitFor("two blocked windows in the Dock") { dock.badgeLabel == "2" }
        controller.terminal.send(txt: "exit\n")
        try await waitFor("only the surviving blocked shell in the Dock") { dock.badgeLabel == "1" }
        otherWindow.close()
        #expect(dock.badgeLabel == nil)
        other.closeSession()
        await drainTerminalCallbacks()
        #expect(dock.badgeLabel == nil)
    }
}
