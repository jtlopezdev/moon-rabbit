// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

struct TerminalWorkspaceSnapshot: Codable {
    static let currentVersion = 1

    let version: Int
    let directories: [String?]
    let selectedTab: Int
    var isRestorable: Bool { version == Self.currentVersion && !directories.isEmpty }

    init(directories: [String?], selectedTab: Int, version: Int = Self.currentVersion) {
        self.version = version
        self.directories = directories
        self.selectedTab = selectedTab
    }
}

struct TerminalWorkspacePlan {
    let tabs: [ShellLaunchPlan]
    let selectedTab: Int

    init?(
        snapshot: TerminalWorkspaceSnapshot, defaultPlan: ShellLaunchPlan,
        availableDirectories: Set<String>
    ) {
        guard snapshot.isRestorable else { return nil }

        tabs = snapshot.directories.map { directory in
            defaultPlan.startingIn(
                directory.flatMap { availableDirectories.contains($0) ? $0 : nil })
        }
        selectedTab =
            snapshot.directories.indices.contains(snapshot.selectedTab) ? snapshot.selectedTab : 0
    }
}
