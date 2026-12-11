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
        make: (TerminalWindowController?) -> TerminalWindowController,
        open: (TerminalWindowController, TerminalWorkspacePlan.Tab) -> Void
    ) {
        guard let plan = restorePlan(from: defaultPlan) else {
            open(make(nil), .init(launchPlan: defaultPlan, customTitle: nil, split: nil))
            return
        }
        // AppKit takes room for the tab bar from the pane area. Attach every tab
        // before laying out splits and giving the first terminal grids to the shells.
        var controllers: [TerminalWindowController] = []
        for _ in plan.tabs { controllers.append(make(controllers.last)) }
        for (controller, tab) in zip(controllers, plan.tabs) {
            open(controller, tab)
            controller.terminalWindow?.setCustomTabTitle(tab.customTitle)
        }
        controllers[plan.selectedTab].window?.revealTerminalTab()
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
        let selection = TerminalWindowSelection.read(in: application)
        let controller = selection.frontController(in: controllers) ?? controllers.first
        return controller?.window.map(snapshot)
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
        guard let window = controller.terminalWindow, let direction = window.splitDirection,
            let secondary = controller.terminalPanes.dropFirst().first
        else { return nil }
        return .init(
            direction: direction, directory: secondary.captureWorkspaceDirectory(),
            selectsSecondary: controller.activePane === secondary,
            dividerFraction: window.splitDividerFraction)
    }
}
