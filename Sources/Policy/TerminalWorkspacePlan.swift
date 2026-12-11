// Copyright (c) 2026 James Lopez
// SPDX-License-Identifier: GPL-3.0-or-later

struct TerminalWorkspaceSnapshot: Codable {
    struct Split: Codable {
        let direction: SplitDirection
        let directory: String?
        let selectsSecondary: Bool
        let dividerFraction: Double?

        init(
            direction: SplitDirection, directory: String?, selectsSecondary: Bool,
            dividerFraction: Double? = nil
        ) {
            self.direction = direction
            self.directory = directory
            self.selectsSecondary = selectsSecondary
            self.dividerFraction = SplitDividerGeometry.validFraction(dividerFraction)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case version, directories, selectedTab, customTabTitles, splits
    }

    private struct TabEntry<Value: Decodable>: Decodable {
        let value: Value?

        init(from decoder: any Decoder) { value = try? Value(from: decoder) }
    }

    static let currentVersion = 1

    let version: Int
    let directories: [String?]
    let selectedTab: Int
    let customTabTitles: [Int: String]?
    let splits: [Int: Split]?
    var isRestorable: Bool { version == Self.currentVersion && !directories.isEmpty }

    var directoryCandidates: Set<String> {
        Set(directories.compactMap { $0 }).union(
            directories.indices.compactMap { splits?[$0]?.directory })
    }

    init(
        directories: [String?], selectedTab: Int, customTabTitles: [Int: String] = [:],
        splits: [Int: Split] = [:], version: Int = Self.currentVersion
    ) {
        self.version = version
        self.directories = directories
        self.selectedTab = selectedTab
        self.customTabTitles = customTabTitles.isEmpty ? nil : customTabTitles
        self.splits = splits.isEmpty ? nil : splits
    }

    init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let version = try fields.decode(Int.self, forKey: .version)
        let directories = try fields.decode([String?].self, forKey: .directories)
        let selectedTab = try fields.decode(Int.self, forKey: .selectedTab)
        let titles = Self.tabEntries(
            String.self, for: .customTabTitles, in: fields,
            indices: directories.indices)
        let splits = Self.tabEntries(
            Split.self, for: .splits, in: fields, indices: directories.indices)
        self.init(
            directories: directories, selectedTab: selectedTab, customTabTitles: titles,
            splits: splits, version: version)
    }

    private static func tabEntries<Value: Decodable>(
        _: Value.Type, for key: CodingKeys, in fields: KeyedDecodingContainer<CodingKeys>,
        indices: Range<Int>
    ) -> [Int: Value] {
        let entries = (try? fields.decode([String: TabEntry<Value>].self, forKey: key)) ?? [:]
        return Dictionary(
            uniqueKeysWithValues: indices.compactMap { index in
                entries[String(index)]?.value.map { (index, $0) }
            })
    }
}

extension TerminalWorkspaceSnapshot.Split {
    private enum CodingKeys: String, CodingKey {
        case direction, directory, selectsSecondary, dividerFraction
    }

    init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            direction: try fields.decode(SplitDirection.self, forKey: .direction),
            directory: try fields.decodeIfPresent(String.self, forKey: .directory),
            selectsSecondary: try fields.decode(Bool.self, forKey: .selectsSecondary),
            dividerFraction: try? fields.decode(Double.self, forKey: .dividerFraction))
    }
}

struct TerminalWorkspacePlan {
    struct Split {
        let direction: SplitDirection
        let launchPlan: ShellLaunchPlan
        let selectsSecondary: Bool
        let dividerFraction: Double?
    }

    struct Tab {
        let launchPlan: ShellLaunchPlan
        let customTitle: String?
        let split: Split?
    }

    let tabs: [Tab]
    let selectedTab: Int

    init?(
        snapshot: TerminalWorkspaceSnapshot, defaultPlan: ShellLaunchPlan,
        availableDirectories: Set<String>
    ) {
        guard snapshot.isRestorable else { return nil }

        func launchPlan(in directory: String?) -> ShellLaunchPlan {
            let available = directory.flatMap { availableDirectories.contains($0) ? $0 : nil }
            return defaultPlan.startingIn(available)
        }
        tabs = snapshot.directories.enumerated().map { index, directory in
            let split = snapshot.splits?[index].map { saved in
                Split(
                    direction: saved.direction, launchPlan: launchPlan(in: saved.directory),
                    selectsSecondary: saved.selectsSecondary,
                    dividerFraction: saved.dividerFraction)
            }
            return Tab(
                launchPlan: launchPlan(in: directory),
                customTitle: snapshot.customTabTitles?[index], split: split)
        }
        selectedTab =
            snapshot.directories.indices.contains(snapshot.selectedTab) ? snapshot.selectedTab : 0
    }
}
