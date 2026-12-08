import AppKit
import Carbon.HIToolbox
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test(arguments: [false, true])
    func quittingAndReopeningRestoresBothSplitShellsAndTheirFocus(below: Bool) async throws {
        let defaults = AppFixture.isolatedDefaults()
        let previousShells = try await saveSplitWorkspace(in: defaults, below: below)
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let tab = try #require(app.delegate.controllers.first)
        let window = try #require(tab.window)
        try #require(tab.paneViews.count == 2)
        let first = try #require(tab.paneViews.first as? LocalProcessTerminalView)
        let second = try #require(tab.paneViews.last as? LocalProcessTerminalView)
        let split = try #require(first.superview?.superview as? NSSplitView)
        #expect(split.isVertical == !below)
        #expect(window.firstResponder === (below ? first : second))
        try await expectSplitWorkspaceOutput("started:/private/var", from: first)
        try await expectSplitWorkspaceOutput("started:/private/etc", from: second)
        let restored = Set([first.process.shellPid, second.process.shellPid])
        #expect(restored.count == 2 && restored.allSatisfy { $0 > 0 })
        #expect(restored.isDisjoint(with: previousShells))
    }

    @Test
    func missingSplitDirectoryFallsBackOnlyForThatPane() async throws {
        let defaults = AppFixture.isolatedDefaults()
        let missing = "/private/tmp/\(UUID().uuidString)"
        try seedWorkspace(
            TerminalWorkspaceSnapshot(
                directories: ["/private/var"], selectedTab: 0,
                splits: [0: .init(direction: .right, directory: missing, selectsSecondary: true)]),
            in: defaults)
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let tab = try #require(app.delegate.controllers.first)
        let terminals = tab.paneViews.compactMap { $0 as? LocalProcessTerminalView }
        try #require(terminals.count == 2)
        try await expectSplitWorkspaceOutput("started:/private/var", from: terminals[0])
        try await expectSplitWorkspaceOutput("started:/private/tmp", from: terminals[1])
        #expect(tab.window?.firstResponder === terminals[1])
    }

    @Test
    func closingARestoredPaneSavesTheSurvivorAsOnePane() async throws {
        let defaults = AppFixture.isolatedDefaults()
        try seedWorkspace(
            TerminalWorkspaceSnapshot(
                directories: ["/private/var"], selectedTab: 0,
                splits: [
                    0: .init(direction: .below, directory: "/private/etc", selectsSecondary: false)
                ]),
            in: defaults)
        try await closeAndSaveWorkspacePane(in: defaults)
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let tab = try #require(app.delegate.controllers.first)
        #expect(tab.paneViews.count == 1)
        try await expectSplitWorkspaceOutput("started:/private/etc", from: tab.terminal)
    }

    @Test
    func aRestoredNativeTabKeepsItsOwnFocusedPaneWhenSelected() async throws {
        let defaults = AppFixture.isolatedDefaults()
        try seedWorkspace(
            TerminalWorkspaceSnapshot(
                directories: ["/private/var", "/private/etc"], selectedTab: 1,
                customTabTitles: [0: "Build", 1: "Review"],
                splits: [
                    0: .init(direction: .right, directory: "/private/tmp", selectsSecondary: true),
                    1: .init(direction: .below, directory: "/private/var", selectsSecondary: false),
                ]), in: defaults)
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let group = try #require(app.delegate.controllers.first?.window?.tabGroup)
        try #require(group.windows.count == 2)
        let first = group.windows[0]
        let second = group.windows[1]
        #expect(group.windows.map(\.tab.title) == ["Build", "Review"])
        #expect(group.selectedWindow === second)
        try expectSplitWorkspaceFocus(in: second, selectsSecondary: false)
        try await app.selectOtherNativeTab(first)
        try expectSplitWorkspaceFocus(in: first, selectsSecondary: true)
    }

    private func expectSplitWorkspaceFocus(in window: NSWindow, selectsSecondary: Bool) throws {
        let tab = try #require(window.windowController as? TerminalWindowController)
        try #require(tab.paneViews.count == 2)
        #expect(window.firstResponder === tab.paneViews[selectsSecondary ? 1 : 0])
    }

    private func closeAndSaveWorkspacePane(in defaults: UserDefaults) async throws {
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let tab = try #require(app.delegate.controllers.first)
        let window = try #require(tab.window)
        try #require(tab.paneViews.count == 2)
        try await waitFor("the restored shells to settle before closing a pane") {
            !tab.requiresCloseConfirmation && tab.terminalPanes.allSatisfy { $0.session.isRunning }
        }
        try app.press("w", keyCode: UInt16(kVK_ANSI_W), in: window)
        try #require(tab.paneViews.count == 1)
        try quitWorkspace(app)
    }

    private func saveSplitWorkspace(in defaults: UserDefaults, below: Bool) async throws -> Set<
        pid_t
    > {
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let tab = try #require(app.delegate.controllers.first)
        let window = try #require(tab.window)
        let first = tab.terminal
        try await changeWorkspaceDirectory(in: first, to: "/private/var")
        let modifiers: NSEvent.ModifierFlags = below ? [.command, .shift] : .command
        try app.press(
            below ? "D" : "d", keyCode: UInt16(kVK_ANSI_D), in: window, modifiers: modifiers)
        let second = tab.terminal
        try #require(second !== first)
        try await changeWorkspaceDirectory(in: second, to: "/private/etc")
        if below { try #require(window.makeFirstResponder(first)) }
        try await waitFor("both shell sessions without foreground jobs") {
            !tab.requiresCloseConfirmation && first.process.running && second.process.running
        }
        let ids = Set([first.process.shellPid, second.process.shellPid])
        try quitWorkspace(app)
        return ids
    }

    private func expectSplitWorkspaceOutput(
        _ marker: String, from terminal: LocalProcessTerminalView
    ) async throws {
        try await waitFor(marker) {
            workspaceOutput(terminal).contains(marker)
        }
    }
}
