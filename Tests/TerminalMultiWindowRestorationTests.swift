// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftTerm
import Testing

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func approvedQuitReopensTwoTabGroupsAndOneStandaloneWindow() async throws {
        let defaults = AppFixture.isolatedDefaults()
        let saved = try await saveMultiWindowWorkspace(in: defaults)
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let tabs = app.delegate.controllers.compactMap(\.terminalWindow)
        try #require(tabs.count == 5)
        try expectRestoredGroups(tabs, front: app.delegate.activeController?.terminalWindow)
        try await expectRestoredWindowShells(tabs, replacing: saved.processes)
        for (title, expected) in saved.frames {
            let window = try #require(tabs.first { $0.customTabTitle == title })
            #expect(abs(window.frame.minX - expected.minX) <= 1)
            #expect(abs(window.frame.minY - expected.minY) <= 1)
            #expect(abs(window.frame.width - expected.width) <= 1)
            #expect(abs(window.frame.height - expected.height) <= 1)
        }
        try await expectInitialSplitGridsAfterSelectingHiddenTab(in: app)
    }

    @Test
    func detachedAndUndersizedSavedWindowsRestoreOnTheCurrentDisplay() throws {
        let defaults = AppFixture.isolatedDefaults()
        let screen = try #require(NSScreen.screens.first?.visibleFrame)
        let displaced = NSRect(
            x: screen.maxX + 5000, y: screen.minY - 5000, width: 470, height: 265)
        let tiny = NSRect(origin: displaced.origin, size: CGSize(width: 1, height: 1))
        let snapshot = TerminalWorkspaceSnapshot(groups: [
            .init(directories: ["/private/tmp"], selectedTab: 0, frame: displaced),
            .init(directories: ["/private/etc"], selectedTab: 0, frame: tiny),
        ])
        try seedWorkspace(snapshot, in: defaults)
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let windows = app.delegate.controllers.compactMap(\.window)
        try #require(windows.count == 2)
        #expect(screen.insetBy(dx: -1, dy: -1).contains(windows[0].frame))
        #expect(windows[0].frame.size == displaced.size)
        #expect(windows[1].frame.width == TerminalWindow.defaultContentRect.width)
        #expect(windows[1].frame.height >= TerminalWindow.defaultContentRect.height)
    }

    @Test
    func nativeTabGroupFitsAnUndersizedSavedFrameWithUsableSplitGrids() async throws {
        let defaults = AppFixture.isolatedDefaults()
        let screen = try #require(NSScreen.screens.first?.visibleFrame)
        let savedFrame = NSRect(
            origin: CGPoint(x: screen.minX + 20, y: screen.minY + 60),
            size: TerminalWindow.minimumFrameSize)
        let snapshot = TerminalWorkspaceSnapshot(groups: [
            .init(
                directories: ["/private/tmp", "/private/var"], selectedTab: 1,
                splits: [0: .init(direction: .below, directory: nil, selectsSecondary: false)],
                frame: savedFrame)
        ])
        try seedWorkspace(snapshot, in: defaults)
        let shell = shellFixture(
            #"printf 'grid:%s' "$(/bin/stty size)" && read -r ignored"#)
        let app = AppFixture(shell, defaults: defaults)
        defer { app.close() }
        let tab = try #require(app.delegate.controllers.first)
        let window = try #require(tab.window)
        try await app.selectOtherNativeTab(window)
        #expect(window.frame.size.height > savedFrame.size.height)
        #expect(window.frame.size == window.minSize)
        #expect(screen.contains(window.frame))
        try await expectUsableFirstSplitGrids(in: tab)
    }

    private func expectUsableFirstSplitGrids(in tab: TerminalWindowController) async throws {
        try #require(tab.terminalPanes.count == 2)
        for pane in tab.terminalPanes {
            let terminal = try #require(pane.view as? LocalProcessTerminalView)
            let minimum = pane.session.minimumViewportSize
            #expect(terminal.bounds.width >= minimum.width)
            #expect(terminal.bounds.height >= minimum.height)
            let grid = terminal.terminalDimensions
            try await waitFor("the first PTY grid") {
                workspaceOutput(terminal).contains("grid:")
            }
            let measured = workspaceOutput(terminal).split(separator: "\n").first
            #expect(measured == "grid:\(grid.rows) \(grid.cols)")
        }
    }

    private func saveMultiWindowWorkspace(in defaults: UserDefaults) async throws
        -> (frames: [String: NSRect], processes: Set<Int32>)
    {
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        let first = try #require(app.delegate.controllers.first)
        try await nameAndSetDirectory(first, title: "Review", directory: "/private/var")
        let build = try await addWorkspaceTab(
            to: first, title: "Build", directory: "/private/etc", in: app)
        let split = try await app.activateAndSplitRight(in: build)
        try await changeWorkspaceDirectory(in: split, to: "/private/tmp")
        let review = try #require(first.terminalWindow)
        try await app.selectOtherNativeTab(review)
        let docs = try await addWorkspaceWindow(
            from: review, title: "Docs", directory: "/private/var", in: app)
        let preview = try await addWorkspaceTab(
            to: docs, title: "Preview", directory: "/private/etc", in: app)
        let standalone = try await addWorkspaceWindow(
            from: try #require(preview.terminalWindow), title: "Notes", directory: "/private/tmp",
            in: app)
        return try await finishMultiWindowWorkspace(
            app,
            selected: [
                review, try #require(preview.terminalWindow),
                try #require(standalone.terminalWindow),
            ])
    }

    private func finishMultiWindowWorkspace(_ app: AppFixture, selected: [TerminalWindow])
        async throws -> (frames: [String: NSRect], processes: Set<Int32>)
    {
        let visible = try #require(NSScreen.main?.visibleFrame)
        let frames = try Dictionary(
            uniqueKeysWithValues: selected.enumerated().map { index, tab in
                let target = NSRect(
                    x: visible.minX + CGFloat(35 + index * 75),
                    y: visible.minY + CGFloat(25 + index * 45),
                    width: CGFloat(470 + index * 45), height: CGFloat(255 + index * 25))
                tab.setFrame(target, display: true)
                return (try #require(tab.customTabTitle), tab.frame)
            })
        let standalone = try #require(selected.last)
        standalone.miniaturize(nil)
        try await waitFor("the standalone workspace to minimize") { standalone.isMiniaturized }
        let front = selected[1]
        front.makeKeyAndOrderFront(nil)
        #expect(app.delegate.activeController?.terminalWindow === front)
        let processes = Set(
            app.delegate.controllers.flatMap(\.paneViews)
                .compactMap { ($0 as? LocalProcessTerminalView)?.process.shellPid })
        try #require(processes.count == 6 && processes.allSatisfy { $0 > 0 })
        try quitWorkspace(app)
        return (frames, processes)
    }

    private func expectRestoredGroups(_ tabs: [TerminalWindow], front: TerminalWindow?) throws {
        let review = try #require(tabs.first { $0.customTabTitle == "Review" })
        let preview = try #require(tabs.first { $0.customTabTitle == "Preview" })
        let notes = try #require(tabs.first { $0.customTabTitle == "Notes" })
        let reviewGroup = try #require(review.tabGroup)
        let previewGroup = try #require(preview.tabGroup)
        #expect(reviewGroup.windows.map(\.tab.title) == ["Review", "Build"])
        #expect(previewGroup.windows.map(\.tab.title) == ["Docs", "Preview"])
        #expect(reviewGroup.selectedWindow === review)
        #expect(previewGroup.selectedWindow === preview)
        #expect(notes.tabGroup?.windows.count ?? 1 == 1)
        #expect(front === preview)
        let build = try #require(tabs.first { $0.customTabTitle == "Build" })
        let controller = try #require(build.windowController as? TerminalWindowController)
        #expect(build.firstResponder === controller.paneViews.last)
    }

    private func expectRestoredWindowShells(_ tabs: [TerminalWindow], replacing old: Set<Int32>)
        async throws
    {
        let directories = [
            "Review": ["/private/var"], "Build": ["/private/etc", "/private/tmp"],
            "Docs": ["/private/var"], "Preview": ["/private/etc"], "Notes": ["/private/tmp"],
        ]
        var restored = Set<Int32>()
        for tab in tabs {
            let controller = try #require(tab.windowController as? TerminalWindowController)
            let panes = controller.paneViews.compactMap { $0 as? LocalProcessTerminalView }
            let title = try #require(tab.customTabTitle)
            let paths = try #require(directories[title])
            try #require(panes.count == paths.count)
            for (pane, directory) in zip(panes, paths) {
                try await waitFor("fresh shell to start in \(directory)") {
                    workspaceOutput(pane).contains("started:\(directory)")
                }
                restored.insert(pane.process.shellPid)
            }
        }
        #expect(restored.count == 6 && restored.allSatisfy { $0 > 0 })
        #expect(restored.isDisjoint(with: old))
    }

    private func expectInitialSplitGridsAfterSelectingHiddenTab(in app: AppFixture) async throws {
        let build = try #require(
            app.delegate.controllers.first { $0.terminalWindow?.customTabTitle == "Build" })
        let window = try #require(build.window)
        let review = try #require(window.tabGroup?.selectedWindow)
        let expectedFrame = review.frame
        review.makeKeyAndOrderFront(nil)
        try await app.selectOtherNativeTab(window)
        #expect(window.frame == expectedFrame)
        for pane in build.paneViews.compactMap({ $0 as? LocalProcessTerminalView }) {
            let grid = pane.terminalDimensions
            #expect(workspaceOutput(pane).contains("initial-grid:\(grid.rows) \(grid.cols)\n"))
        }
    }

    private func addWorkspaceTab(
        to source: TerminalWindowController, title: String, directory: String, in app: AppFixture
    ) async throws -> TerminalWindowController {
        let window = try #require(source.window)
        window.makeKeyAndOrderFront(nil)
        try app.press("t", keyCode: 17, in: window)
        let tab = try #require(app.delegate.controllers.last)
        try #require(tab !== source && tab.window?.tabGroup === window.tabGroup)
        try await nameAndSetDirectory(tab, title: title, directory: directory)
        return tab
    }

    private func addWorkspaceWindow(
        from source: TerminalWindow, title: String, directory: String, in app: AppFixture
    ) async throws -> TerminalWindowController {
        try app.press("n", keyCode: 45, in: source)
        let tab = try #require(app.delegate.controllers.last)
        try #require(tab.window !== source)
        try await nameAndSetDirectory(tab, title: title, directory: directory)
        return tab
    }

    private func nameAndSetDirectory(
        _ controller: TerminalWindowController, title: String, directory: String
    ) async throws {
        let window = try #require(controller.terminalWindow)
        window.setCustomTabTitle(title)
        try await changeWorkspaceDirectory(in: controller.terminal, to: directory)
    }
}
