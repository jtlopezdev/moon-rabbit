import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func anExplicitTitleOverridesTheDirectoryUntilCleared() async throws {
        let app = AppFixture(directoryTitleFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let terminal = controller.terminal
        terminal.send(txt: "title\n")
        try await waitFor("explicit title") { window.tab.title == "Logs" }
        try expectCenteredWindowTitle("Logs", in: window)
        try await changeDirectory(to: "var", in: terminal)
        _ = try app.splitRight(in: controller)
        try chooseFocusOtherPane(in: app)
        #expect(controller.terminal === terminal)
        #expect(window.tab.title == "Logs")
        #expect(window.tab.toolTip == "Logs")

        terminal.send(txt: "clear\n")
        try await waitFor("the current directory to replace the explicit title") {
            window.tab.title == "var"
        }
        try expectCenteredWindowTitle("var", in: window)
        #expect(window.tab.toolTip == "/private/var")
    }

    @Test
    func anInactiveTabKeepsItsLabelUntilSelected() async throws {
        let app = AppFixture(directoryTitleFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let second = try await openDirectoryTab(from: window, in: app)
        try await changeDirectory(to: "var", in: controller.terminal)
        #expect(window.tab.title == "tmp")
        #expect(window.tab.toolTip == "/private/tmp")
        #expect(window.tabGroup?.selectedWindow === second.window)

        try await app.selectOtherNativeTab(window)
        try await waitFor("the selected tab's title to refresh") {
            window.tabGroup?.selectedWindow === window && window.tab.title == "var"
        }
        #expect(window.tab.toolTip == "/private/var")
        try expectCenteredWindowTitle("var", in: window)
    }

    @Test
    func aSplitInheritsTheActualDirectoryAndFocusRefreshesTheTitle() async throws {
        let app = AppFixture(directoryTitleFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        let left = controller.terminal
        try await changeDirectory(to: "var", in: left)
        #expect(window.tab.title == "tmp")

        let right = try app.splitRight(in: controller)
        try await waitFor("the split to start in the left shell's current directory") {
            directoryOutput(right).contains("start:/private/var")
        }
        #expect(window.tab.title == "var")
        try await changeDirectory(to: "etc", in: right)
        #expect(window.tab.title == "var")

        try chooseFocusOtherPane(in: app)
        #expect(controller.terminal === left)
        #expect(window.tab.title == "var")
        try chooseFocusOtherPane(in: app)
        #expect(controller.terminal === right)
        #expect(window.tab.title == "etc")
        #expect(window.tab.toolTip == "/private/etc")
    }

    @Test
    func bringingAWindowForwardRefreshesItsDirectoryTitle() async throws {
        let app = AppFixture(directoryTitleFixture)
        defer { app.close() }
        let controller = try #require(app.delegate.controllers.first)
        let window = try #require(controller.window)
        window.orderOut(nil)
        try #require(!window.isVisible)
        try await changeDirectory(to: "var", in: controller.terminal)
        #expect(window.title == "tmp")

        window.makeKeyAndOrderFront(nil)
        try await waitFor("the title to refresh when the window becomes key") {
            window.title == "var"
        }
        #expect(window.tab.toolTip == "/private/var")
    }

    private var directoryTitleFixture: ShellLaunchPlan {
        shellFixture(
            #"""
            printf 'start:%s\n' "$PWD"
            while IFS= read -r action; do
                case "$action" in
                    var|etc) cd "/private/$action" || exit 1; printf 'changed:%s\n' "$PWD" ;;
                    title) printf '\033]0;Logs\007' ;;
                    clear) printf '\033]0; \007' ;;
                esac
            done
            """#)
    }

    private func changeDirectory(to folder: String, in terminal: LocalProcessTerminalView)
        async throws
    {
        terminal.send(txt: "\(folder)\n")
        try await waitFor("the shell to change to \(folder)") {
            directoryOutput(terminal).contains("changed:/private/\(folder)")
        }
    }

    private func directoryOutput(_ terminal: LocalProcessTerminalView) -> String {
        String(decoding: terminal.getBufferAsData(), as: UTF8.self)
    }

    private func openDirectoryTab(from window: NSWindow, in app: AppFixture) async throws
        -> TerminalWindowController
    {
        try app.press("t", keyCode: 17, in: window)
        let tab = try #require(app.delegate.controllers.last)
        try await waitFor("the second native tab to become selected") {
            window.tabGroup?.selectedWindow === tab.window && tab.window !== window
        }
        return tab
    }

    private func chooseFocusOtherPane(in app: AppFixture) throws {
        let menu = try #require(app.application.mainMenu?.item(withTitle: "Window")?.submenu)
        let item = try #require(menu.item(withTitle: "Focus Other Pane"))
        let action = try #require(item.action)
        try #require(app.application.sendAction(action, to: item.target, from: item))
    }
}
