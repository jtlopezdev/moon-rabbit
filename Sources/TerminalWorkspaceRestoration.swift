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
        open: (TerminalWindowController?, ShellLaunchPlan) -> TerminalWindowController
    ) {
        guard let plan = restorePlan(from: defaultPlan) else {
            _ = open(nil, defaultPlan)
            return
        }
        var previous: TerminalWindowController?
        var selectedWindow: NSWindow?
        for (index, launch) in plan.tabs.enumerated() {
            let controller = open(previous, launch)
            previous = controller
            if index == plan.selectedTab { selectedWindow = controller.window }
        }
        if let selectedWindow {
            selectedWindow.tabGroup?.selectedWindow = selectedWindow
            selectedWindow.makeKeyAndOrderFront(nil)
        }
    }

    private func restorePlan(from defaultPlan: ShellLaunchPlan) -> TerminalWorkspacePlan? {
        guard let data = defaults.data(forKey: Self.key),
            let snapshot = try? JSONDecoder().decode(TerminalWorkspaceSnapshot.self, from: data),
            snapshot.isRestorable
        else { return nil }

        let directories = Set(snapshot.directories.compactMap { $0 }).filter(isUsableLocalDirectory)
        return TerminalWorkspacePlan(
            snapshot: snapshot, defaultPlan: defaultPlan, availableDirectories: directories)
    }

    func save(in application: NSApplication, controllers: [TerminalWindowController]) {
        guard let window = workspaceWindow(in: application, controllers: controllers) else {
            defaults.removeObject(forKey: Self.key)
            return
        }
        let group = window.tabGroup
        let selectedWindow = group?.selectedWindow ?? window
        let tabs = (group?.windows ?? [window]).compactMap {
            $0.windowController as? TerminalWindowController
        }
        let selectedTab = tabs.firstIndex { $0.window === selectedWindow } ?? 0
        let snapshot = TerminalWorkspaceSnapshot(
            directories: tabs.map(\.shellDirectory), selectedTab: selectedTab)
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: Self.key)
        }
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
