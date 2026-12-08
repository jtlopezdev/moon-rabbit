// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

struct TerminalWorkspaceSnapshot: Codable {
    static let currentVersion = 1

    let version: Int
    let directories: [String?]
    let selectedTab: Int
    let customTabTitles: [Int: String]?
    var isRestorable: Bool { version == Self.currentVersion && !directories.isEmpty }

    init(
        directories: [String?], selectedTab: Int, customTabTitles: [Int: String] = [:],
        version: Int = Self.currentVersion
    ) {
        self.version = version
        self.directories = directories
        self.selectedTab = selectedTab
        self.customTabTitles = customTabTitles.isEmpty ? nil : customTabTitles
    }
}

struct TerminalWorkspacePlan {
    struct Tab {
        let launchPlan: ShellLaunchPlan
        let customTitle: String?
    }

    let tabs: [Tab]
    let selectedTab: Int

    init?(
        snapshot: TerminalWorkspaceSnapshot, defaultPlan: ShellLaunchPlan,
        availableDirectories: Set<String>
    ) {
        guard snapshot.isRestorable else { return nil }

        tabs = snapshot.directories.enumerated().map { index, directory in
            let available = directory.flatMap { availableDirectories.contains($0) ? $0 : nil }
            return Tab(
                launchPlan: defaultPlan.startingIn(available),
                customTitle: snapshot.customTabTitles?[index])
        }
        selectedTab =
            snapshot.directories.indices.contains(snapshot.selectedTab) ? snapshot.selectedTab : 0
    }
}
