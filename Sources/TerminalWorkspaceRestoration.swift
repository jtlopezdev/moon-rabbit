// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

@MainActor
struct TerminalWorkspaceRestoration {
    private struct WindowGroup {
        let selected: NSWindow
        let tabs: [TerminalWindowController]
    }

    private typealias MakeTab = (TerminalWindowController?) -> TerminalWindowController
    private typealias OpenTab = (TerminalWindowController, TerminalWorkspacePlan.Tab) -> Void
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
        let visibleFrames = NSScreen.screens.map(\.visibleFrame)
        let selectedWindows = plan.groups.map {
            reopen($0, on: visibleFrames, make: make, open: open)
        }
        selectedWindows[plan.frontGroup]?.revealTerminalTab()
    }

    private func reopen(
        _ group: TerminalWorkspacePlan.Group, on visibleFrames: [CGRect],
        make: MakeTab, open: OpenTab
    ) -> NSWindow? {
        var controllers: [TerminalWindowController] = []
        for tab in group.tabs {
            let controller = make(controllers.last)
            controller.terminalWindow?.setCustomTabTitle(tab.customTitle)
            controllers.append(controller)
        }
        // Attach the native tab bar before measuring the group's minimum size and launching shells.
        if let root = controllers.first?.window {
            place(root.tabGroup?.selectedWindow ?? root, at: group.frame, on: visibleFrames)
        }
        for (controller, tab) in zip(controllers, group.tabs) { open(controller, tab) }
        let selected = controllers[group.selectedTab].window
        selected?.tabGroup?.selectedWindow = selected
        return selected
    }

    private func place(_ window: NSWindow, at savedFrame: CGRect?, on visibleFrames: [CGRect]) {
        if let frame = TerminalWorkspaceFrame.fit(
            savedFrame, in: visibleFrames, minimumSize: TerminalWindow.minimumFrameSize,
            nativeMinimumSize: window.minSize)
        {
            window.setFrame(frame, display: false)
        }
    }

    private func restorePlan(from defaultPlan: ShellLaunchPlan) -> TerminalWorkspacePlan? {
        guard let data = defaults.data(forKey: Self.key),
            let snapshot = try? JSONDecoder().decode(TerminalWorkspaceSnapshot.self, from: data)
        else { return nil }

        let directories = snapshot.directoryCandidates.filter(isUsableLocalDirectory)
        return TerminalWorkspacePlan(
            snapshot: snapshot, defaultPlan: defaultPlan, availableDirectories: directories)
    }

    func snapshot(in application: NSApplication, controllers: [TerminalWindowController])
        -> TerminalWorkspaceSnapshot?
    {
        let groups = windowGroups(in: controllers)
        guard !groups.isEmpty else { return nil }
        let selection = TerminalWindowSelection.read(in: application)
        let front = selection.frontController(in: controllers)
        let index = groups.firstIndex { group in group.tabs.contains { $0 === front } } ?? 0
        return TerminalWorkspaceSnapshot(groups: groups.map(snapshot), frontGroup: index)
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

    private func windowGroups(in controllers: [TerminalWindowController]) -> [WindowGroup] {
        let windows = controllers.compactMap(\.window)
        let owners = Set(windows.map(ObjectIdentifier.init))
        var seen = Set<ObjectIdentifier>()
        return windows.compactMap { window in
            let group = window.tabGroup
            let id = group.map(ObjectIdentifier.init) ?? ObjectIdentifier(window)
            guard seen.insert(id).inserted else { return nil }
            let selected = group?.selectedWindow ?? window
            let tabs = (group?.windows ?? [window]).compactMap { tab in
                owners.contains(ObjectIdentifier(tab))
                    ? tab.windowController as? TerminalWindowController : nil
            }
            return WindowGroup(selected: selected, tabs: tabs)
        }
    }

    private func snapshot(_ group: WindowGroup) -> TerminalWorkspaceSnapshot.Group {
        let tabs = group.tabs
        let selectedTab = tabs.firstIndex { $0.window === group.selected } ?? 0
        let customTabTitles = Dictionary(
            uniqueKeysWithValues: tabs.enumerated().compactMap {
                index, controller -> (Int, String)? in
                controller.terminalWindow?.customTabTitle.map { (index, $0) }
            })
        let splits = Dictionary(
            uniqueKeysWithValues: tabs.enumerated().compactMap { index, controller in
                savedSplit(in: controller).map { (index, $0) }
            })
        return TerminalWorkspaceSnapshot.Group(
            directories: tabs.map { $0.terminalPanes.first?.captureWorkspaceDirectory() },
            selectedTab: selectedTab, customTabTitles: customTabTitles, splits: splits,
            frame: group.selected.frame)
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
