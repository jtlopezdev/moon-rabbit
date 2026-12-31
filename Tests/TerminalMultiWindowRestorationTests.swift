// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftTerm

@testable import MoonRabbit

extension TerminalWindowTests {
    @Test
    func approvedQuitReopensTwoTabGroupsAndOneStandaloneWindow() async throws {
        let defaults = AppFixture.isolatedDefaults()
        let saved = try await saveMultiWindowWorkspace(in: defaults)
        let app = AppFixture(workspaceShell, defaults: defaults).scoped()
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
        let screen = try #require(NSScreen.screens.first?.visibleFrame)
        let displaced = NSRect(
            x: screen.maxX + 5000, y: screen.minY - 5000, width: 470, height: 265)
        let tiny = NSRect(origin: displaced.origin, size: CGSize(width: 1, height: 1))
        let snapshot = TerminalWorkspaceSnapshot(groups: [
            .init(directories: ["/private/tmp"], selectedTab: 0, frame: displaced),
            .init(directories: ["/private/etc"], selectedTab: 0, frame: tiny),
        ])
        let defaults = try savedWorkspace(snapshot)
        let app = AppFixture(workspaceShell, defaults: defaults).scoped()
        let windows = app.delegate.controllers.compactMap(\.window)
        try #require(windows.count == 2)
        #expect(screen.insetBy(dx: -1, dy: -1).contains(windows[0].frame))
        #expect(windows[0].frame.size == displaced.size)
        #expect(windows[1].frame.width == TerminalWindow.defaultContentRect.width)
        #expect(windows[1].frame.height >= TerminalWindow.defaultContentRect.height)
    }

    @Test
    func nativeTabGroupFitsAnUndersizedSavedFrameWithUsableSplitGrids() async throws {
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
        let defaults = try savedWorkspace(snapshot)
        let shell = shellFixture(
            #"printf 'grid:%s' "$(/bin/stty size)" && read -r ignored"#)
        let (app, tab, window) = try AppFixture(shell, defaults: defaults).openWindow()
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
            try await expectOutput("grid:", in: terminal.transcript)
            let measured = terminal.transcript.split(separator: "\n").first
            #expect(measured == "grid:\(grid.rows) \(grid.cols)")
        }
    }

    private typealias WorkspaceTab = (title: String, directory: String, split: String?)

    // The selected tab in each window supplies the next Window command.
    private var layout: [(selected: Int, tabs: [WorkspaceTab])] {
        [
            (0, [("Review", "/private/var", nil), ("Build", "/private/etc", "/private/tmp")]),
            (1, [("Docs", "/private/var", nil), ("Preview", "/private/etc", nil)]),
            (0, [("Notes", "/private/tmp", nil)]),
        ]
    }

    private func saveMultiWindowWorkspace(in defaults: UserDefaults) async throws
        -> (frames: [String: NSRect], processes: Set<Int32>)
    {
        let app = AppFixture(workspaceShell, defaults: defaults)
        defer { app.close() }
        var selected: [TerminalWindow] = []
        for group in layout {
            var windows: [TerminalWindow] = []
            for tab in group.tabs {
                let controller = try openWorkspaceTab(
                    in: app, after: windows.last, from: selected.last)
                let window = try #require(controller.terminalWindow)
                window.setCustomTabTitle(tab.title)
                try await changeWorkspaceDirectory(in: controller.terminal, to: tab.directory)
                if let path = tab.split {
                    let split = try await app.activateAndSplitRight(in: controller)
                    try await changeWorkspaceDirectory(in: split, to: path)
                }
                windows.append(window)
            }
            let window = windows[group.selected]
            if window !== windows.last { try await app.selectOtherNativeTab(window) }
            selected.append(window)
        }
        return try await finishMultiWindowWorkspace(app, selected: selected)
    }

    private func openWorkspaceTab(
        in app: AppFixture, after tab: TerminalWindow?, from previous: TerminalWindow?
    ) throws -> TerminalWindowController {
        if let tab {
            tab.makeKeyAndOrderFront(nil)
            let source = try #require(tab.windowController as? TerminalWindowController)
            let next = try app.open(.newTab, in: tab)
            try #require(next !== source && next.window?.tabGroup === tab.tabGroup)
            return next
        }
        guard let previous else { return try #require(app.delegate.controllers.first) }
        let next = try app.open(.newWindow, in: previous)
        try #require(next.window !== previous)
        return next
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
        for (index, group) in layout.enumerated() {
            let name = group.tabs[group.selected].title
            let selected = try #require(tabs.first { $0.customTabTitle == name })
            if group.tabs.count == 1 {
                #expect(selected.tabGroup?.windows.count ?? 1 == 1)
            } else {
                let native = try #require(selected.tabGroup)
                #expect(native.windows.map(\.tab.title) == group.tabs.map(\.title))
                #expect(native.selectedWindow === selected)
            }
            if index == 1 { #expect(front === selected) }
        }
        let build = try #require(tabs.first { $0.customTabTitle == "Build" })
        let controller = try #require(build.windowController as? TerminalWindowController)
        #expect(build.firstResponder === controller.paneViews.last)
    }

    private func expectRestoredWindowShells(_ tabs: [TerminalWindow], replacing old: Set<Int32>)
        async throws
    {
        let spec = layout.flatMap(\.tabs)
        var restored = Set<Int32>()
        for tab in tabs {
            let controller = try #require(tab.windowController as? TerminalWindowController)
            let panes = controller.paneViews.compactMap { $0 as? LocalProcessTerminalView }
            let title = try #require(tab.customTabTitle)
            let expected = try #require(spec.first { $0.title == title })
            let paths = [expected.directory, expected.split].compactMap { $0 }
            try await expectWorkspaceShells(panes, in: paths)
            restored.formUnion(panes.map { $0.process.shellPid })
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
            #expect(pane.transcript.contains("initial-grid:\(grid.rows) \(grid.cols)\n"))
        }
    }
}
