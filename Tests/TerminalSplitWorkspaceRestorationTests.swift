import AppKit
import Carbon.HIToolbox
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    private struct SplitGeometry {
        let extent: CGFloat
        let fraction: CGFloat
    }

    private struct SavedSplitWorkspace {
        let shellPIDs: Set<pid_t>
        let geometry: SplitGeometry
    }

    @Test(arguments: [false, true])
    func quittingAndReopeningRestoresBothSplitShellsAndTheirFocus(below: Bool) async throws {
        let defaults = AppFixture.isolatedDefaults()
        let saved = try await saveSplitWorkspace(in: defaults, below: below)
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let tab = try #require(app.delegate.controllers.first)
        let window = try #require(tab.window)
        try #require(tab.paneViews.count == 2)
        let first = try #require(tab.paneViews.first as? LocalProcessTerminalView)
        let second = try #require(tab.paneViews.last as? LocalProcessTerminalView)
        let split = try #require(first.superview?.superview as? NSSplitView)
        #expect(split.isVertical == !below)
        try expectRestoredDivider(in: split, saved: saved.geometry)
        #expect(window.firstResponder === (below ? first : second))
        try await expectSplitWorkspaceOutput("started:/private/var", from: first)
        try await expectSplitWorkspaceOutput("started:/private/etc", from: second)
        try await expectInitialGrid(in: first)
        try await expectInitialGrid(in: second)
        let restored = Set([first.process.shellPid, second.process.shellPid])
        #expect(restored.count == 2 && restored.allSatisfy { $0 > 0 })
        #expect(restored.isDisjoint(with: saved.shellPIDs))
    }

    @Test
    func missingSplitDirectoryFallsBackOnlyForThatPane() async throws {
        let defaults = AppFixture.isolatedDefaults()
        let missing = "/private/tmp/\(UUID().uuidString)"
        try seedWorkspace(
            TerminalWorkspaceSnapshot(groups: [
                .init(
                    directories: ["/private/var"], selectedTab: 0,
                    splits: [
                        0: .init(direction: .right, directory: missing, selectsSecondary: true)
                    ])
            ]),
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
            TerminalWorkspaceSnapshot(groups: [
                .init(
                    directories: ["/private/var"], selectedTab: 0,
                    splits: [
                        0: .init(
                            direction: .below, directory: "/private/etc", selectsSecondary: false)
                    ])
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
        seedSplitWorkspaceTabs(in: defaults)
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let group = try #require(app.delegate.controllers.first?.window?.tabGroup)
        try #require(group.windows.count == 2)
        let first = group.windows[0]
        let second = group.windows[1]
        #expect(group.windows.map(\.tab.title) == ["Build", "Review"])
        #expect(group.selectedWindow === second)
        try expectSplitWorkspaceFocus(in: second, selectsSecondary: false)
        try await expectRestoredTabGeometry(in: second, fraction: 0.60)
        try await app.selectOtherNativeTab(first)
        try expectSplitWorkspaceFocus(in: first, selectsSecondary: true)
        try await expectRestoredTabGeometry(in: first, fraction: 0.30)
    }

    @Test(arguments: [SplitDirection.right, .below], [0.001, 0.999])
    func nearCollapsedRestoredSplitsFitAVisibleTerminalGridAndFind(
        direction: SplitDirection, fraction: Double
    ) throws {
        let defaults = AppFixture.isolatedDefaults()
        let saved = TerminalWorkspaceSnapshot.Split(
            direction: direction, directory: "/private/etc", selectsSecondary: fraction > 0.5,
            dividerFraction: fraction)
        let group = TerminalWorkspaceSnapshot.Group(
            directories: ["/private/var"], selectedTab: 0, splits: [0: saved])
        try seedWorkspace(.init(groups: [group]), in: defaults)
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let tab = try #require(app.delegate.controllers.first)
        try #require(tab.paneViews.count == 2)
        let terminal = tab.terminal
        try #require(terminal === tab.paneViews[fraction < 0.5 ? 0 : 1])
        let split = try #require(terminal.superview?.superview as? NSSplitView)
        let gridSize = terminal.getOptimalFrameSize().size
        #expect(
            terminal.bounds.width >= gridSize.width && terminal.bounds.height >= gridSize.height)
        #expect(abs(try splitGeometry(in: split).fraction - fraction) < 0.20)
        try expectFindAtLimit(in: terminal, app: app)
    }

    private func seedSplitWorkspaceTabs(in defaults: UserDefaults) {
        let json = #"""
            {
              "version": 1,
              "directories": ["/private/var", "/private/etc"],
              "selectedTab": 1,
              "customTabTitles": {"0": "Build", "1": "Review"},
              "splits": {
                "0": {"direction": "below", "directory": "/private/tmp",
                      "selectsSecondary": true, "dividerFraction": 0.30},
                "1": {"direction": "right", "directory": "/private/var",
                      "selectsSecondary": false, "dividerFraction": 0.60}
              }
            }
            """#
        defaults.set(Data(json.utf8), forKey: "terminalWorkspace")
    }

    private func expectRestoredTabGeometry(in window: NSWindow, fraction: CGFloat) async throws {
        let tab = try #require(window.windowController as? TerminalWindowController)
        let terminals = tab.paneViews.compactMap { $0 as? LocalProcessTerminalView }
        try #require(terminals.count == 2)
        let split = try #require(terminals.first?.superview?.superview as? NSSplitView)
        let geometry = try splitGeometry(in: split)
        #expect(abs(geometry.fraction - fraction) < 0.01)
        for terminal in terminals { try await expectInitialGrid(in: terminal) }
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

    private func saveSplitWorkspace(in defaults: UserDefaults, below: Bool) async throws
        -> SavedSplitWorkspace
    {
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
        let geometry = try moveWorkspaceDivider(in: window, first: first)
        if below { try #require(window.makeFirstResponder(first)) }
        try await waitFor("both shell sessions without foreground jobs") {
            !tab.requiresCloseConfirmation && first.process.running && second.process.running
        }
        let ids = Set([first.process.shellPid, second.process.shellPid])
        try quitWorkspace(app)
        return SavedSplitWorkspace(shellPIDs: ids, geometry: geometry)
    }

    private func moveWorkspaceDivider(in window: NSWindow, first: LocalProcessTerminalView) throws
        -> SplitGeometry
    {
        let savedSize = NSSize(width: window.frame.width + 100, height: window.frame.height + 100)
        window.setContentSize(savedSize)
        window.contentView?.layoutSubtreeIfNeeded()
        let split = try #require(first.superview?.superview as? NSSplitView)
        let divider = try #require(
            split.accessibilitySplitters()?.first as? any NSAccessibilityProtocol)
        try #require(divider.accessibilityRole() == .splitter)
        let extent = try splitGeometry(in: split).extent
        divider.setAccessibilityValue(NSNumber(value: extent * 0.30))
        let resized = try splitGeometry(in: split)
        try #require(abs(resized.fraction - 0.30) < 0.01)
        return resized
    }

    private func splitGeometry(in split: NSSplitView) throws -> SplitGeometry {
        let first = try #require(split.arrangedSubviews.first).frame
        let span = split.isVertical ? first.width : first.height
        let extent =
            (split.isVertical ? split.bounds.width : split.bounds.height)
            - split.dividerThickness
        try #require(extent > 0)
        return SplitGeometry(extent: extent, fraction: span / extent)
    }

    private func expectRestoredDivider(in split: NSSplitView, saved: SplitGeometry) throws {
        let restored = try splitGeometry(in: split)
        #expect(abs(restored.extent - saved.extent) <= 1)
        #expect(abs(restored.fraction - saved.fraction) < 0.01)
    }

    private func expectInitialGrid(in terminal: LocalProcessTerminalView) async throws {
        let grid = terminal.terminalDimensions
        try await expectSplitWorkspaceOutput(
            "initial-grid:\(grid.rows) \(grid.cols)\n", from: terminal)
    }

    private func expectSplitWorkspaceOutput(
        _ marker: String, from terminal: LocalProcessTerminalView
    ) async throws {
        try await waitFor(marker) {
            workspaceOutput(terminal).contains(marker)
        }
    }
}
