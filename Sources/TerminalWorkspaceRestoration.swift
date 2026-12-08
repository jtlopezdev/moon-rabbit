// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
struct TerminalWorkspaceRestoration {
    private static let key = "terminalWorkspace"
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func reopen(
        from defaultPlan: ShellLaunchPlan,
        open: (TerminalWindowController?, TerminalWorkspacePlan.Tab) -> TerminalWindowController
    ) {
        guard let plan = restorePlan(from: defaultPlan) else {
            _ = open(
                nil,
                TerminalWorkspacePlan.Tab(launchPlan: defaultPlan, customTitle: nil, split: nil))
            return
        }
        var previous: TerminalWindowController?
        var selectedWindow: NSWindow?
        for (index, tab) in plan.tabs.enumerated() {
            let controller = open(previous, tab)
            (controller.window as? TerminalWindow)?.setCustomTabTitle(tab.customTitle)
            previous = controller
            if index == plan.selectedTab { selectedWindow = controller.window }
        }
        selectedWindow?.revealTerminalTab()
    }

    private func restorePlan(from defaultPlan: ShellLaunchPlan) -> TerminalWorkspacePlan? {
        guard let data = defaults.data(forKey: Self.key),
            let snapshot = try? JSONDecoder().decode(TerminalWorkspaceSnapshot.self, from: data),
            snapshot.isRestorable
        else { return nil }

        let directories = snapshot.directoryCandidates.filter(isUsableLocalDirectory)
        return TerminalWorkspacePlan(
            snapshot: snapshot, defaultPlan: defaultPlan, availableDirectories: directories)
    }

    func snapshot(in application: NSApplication, controllers: [TerminalWindowController])
        -> TerminalWorkspaceSnapshot?
    {
        workspaceWindow(in: application, controllers: controllers).map(snapshot)
    }

    func save(_ snapshot: TerminalWorkspaceSnapshot?) {
        guard let snapshot else {
            defaults.removeObject(forKey: Self.key)
            return
        }
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: Self.key)
        }
    }

    private func snapshot(in window: NSWindow) -> TerminalWorkspaceSnapshot {
        let group = window.tabGroup
        let selectedWindow = group?.selectedWindow ?? window
        let tabs = (group?.windows ?? [window]).compactMap {
            $0.windowController as? TerminalWindowController
        }
        let selectedTab = tabs.firstIndex { $0.window === selectedWindow } ?? 0
        let customTabTitles = Dictionary(
            uniqueKeysWithValues: tabs.enumerated().compactMap {
                index, controller -> (Int, String)? in
                guard let title = (controller.window as? TerminalWindow)?.customTabTitle else {
                    return nil
                }
                return (index, title)
            })
        let splits = Dictionary(
            uniqueKeysWithValues: tabs.enumerated().compactMap { index, controller in
                savedSplit(in: controller).map { (index, $0) }
            })
        return TerminalWorkspaceSnapshot(
            directories: tabs.map { $0.terminalPanes.first?.captureWorkspaceDirectory() },
            selectedTab: selectedTab, customTabTitles: customTabTitles, splits: splits)
    }

    private func savedSplit(in controller: TerminalWindowController) -> TerminalWorkspaceSnapshot
        .Split?
    {
        guard let direction = controller.terminalWindow?.splitDirection,
            let secondary = controller.terminalPanes.dropFirst().first
        else { return nil }
        return .init(
            direction: direction, directory: secondary.captureWorkspaceDirectory(),
            selectsSecondary: controller.activePane === secondary)
    }

    private func workspaceWindow(
        in application: NSApplication, controllers: [TerminalWindowController]
    ) -> NSWindow? {
        let focused = [application.keyWindow, application.mainWindow].compactMap { $0 }
        let ordered = focused + application.orderedWindows
        let windows = ordered.lazy.map { $0.sheetParent ?? $0 }
        return windows.first { window in controllers.contains { $0.window === window } }
            ?? controllers.first?.window
    }
}
